require "parser/ruby34"

module Parser
  class FileParser
    ParsedClass = Data.define(
      :name, :superclass, :file_path,
      :methods, :instance_variables, :includes, :extends,
      :class_body_node, :source_lines,
      :kind  # :class or :module — used to tailor metric checks (e.g. LCOM4 is inapplicable for modules)
    )

    ParsedMethod = Data.define(:name, :node, :visibility)

    NESTED_SCOPES = %i[class module].freeze

    attr_reader :source

    def initialize(file_path)
      @file_path = file_path
      @source = File.read(file_path)
    end

    def call
      buffer = ::Parser::Source::Buffer.new(@file_path, source: @source)
      parser = ::Parser::Ruby34.new
      ast = parser.parse(buffer)
      return [] unless ast

      source_lines = @source.lines
      extract_classes(ast, source_lines)
    rescue ::Parser::SyntaxError => e
      Rails.logger.warn "[FileParser] Syntax error in #{@file_path}, skipping: #{e.message}"
      []
    rescue => e
      Rails.logger.warn "[FileParser] Failed to parse #{@file_path}, skipping: #{e.message}"
      []
    end

    private

    def extract_classes(node, source_lines, namespace = [])
      return [] unless node.is_a?(AST::Node)

      results = []

      case node.type
      when :class
        class_name_node, superclass_node, body = *node
        name = full_name(class_name_node, namespace)
        superclass = superclass_node ? const_name(superclass_node) : nil

        methods = extract_methods(body)
        ivars = extract_instance_variables(body)
        includes = extract_mixins(body, :include)
        extends = extract_mixins(body, :extend)

        results << ParsedClass.new(
          name: name,
          superclass: superclass,
          file_path: @file_path,
          methods: methods,
          instance_variables: ivars,
          includes: includes,
          extends: extends,
          class_body_node: body,
          source_lines: own_lines(node, body, source_lines),
          kind: :class
        )

        results += extract_classes(body, source_lines, namespace + [ const_name(class_name_node) ]) if body
      when :module
        mod_name_node, body = *node
        mod_name = full_name(mod_name_node, namespace)

        mod_methods = extract_methods(body)
        if mod_methods.any?
          results << ParsedClass.new(
            name: mod_name,
            superclass: nil,
            file_path: @file_path,
            methods: mod_methods,
            instance_variables: extract_instance_variables(body),
            includes: extract_mixins(body, :include),
            extends: extract_mixins(body, :extend),
            class_body_node: body,
            source_lines: own_lines(node, body, source_lines),
            kind: :module
          )
        end

        results += extract_classes(body, source_lines, namespace + [ const_name(mod_name_node) ]) if body
      else
        node.children.each do |child|
          results += extract_classes(child, source_lines, namespace) if child.is_a?(AST::Node)
        end
      end

      results
    end

    VISIBILITY_MODIFIERS = %i[public private protected].freeze

    def extract_methods(node)
      return [] unless node.is_a?(AST::Node)

      methods = []
      current_visibility = :public
      explicit_visibility = {}

      if node.type == :begin
        node.children.each do |child|
          next unless child.is_a?(AST::Node)

          case child.type
          when :send
            receiver, modifier, *args = *child
            next unless receiver.nil? && VISIBILITY_MODIFIERS.include?(modifier)

            # Only a bare `private` switches the default for the methods below;
            # `private :foo` and `private def foo` affect just the named methods.
            if args.empty?
              current_visibility = modifier
            else
              args.each do |arg|
                next unless arg.is_a?(AST::Node)

                if arg.type == :def
                  methods << ParsedMethod.new(name: arg.children[0], node: arg, visibility: modifier)
                elsif %i[sym str].include?(arg.type)
                  explicit_visibility[arg.children[0].to_sym] = modifier
                end
              end
            end
          when :def
            methods << ParsedMethod.new(
              name: child.children[0],
              node: child,
              visibility: current_visibility
            )
          end
        end
        methods = methods.map { |m| explicit_visibility.key?(m.name) ? m.with(visibility: explicit_visibility[m.name]) : m }
      elsif node.type == :def
        methods << ParsedMethod.new(
          name: node.children[0],
          node: node,
          visibility: :public
        )
      elsif node.type == :send && node.children[0].nil? && VISIBILITY_MODIFIERS.include?(node.children[1])
        node.children[2..].each do |arg|
          next unless arg.is_a?(AST::Node) && arg.type == :def

          methods << ParsedMethod.new(name: arg.children[0], node: arg, visibility: node.children[1])
        end
      end

      methods
    end

    def extract_instance_variables(node)
      return [] unless node.is_a?(AST::Node)

      ivars = Set.new
      collect_ivars(node, ivars)
      ivars.to_a
    end

    def collect_ivars(root, ivars)
      AstBoundedWalk.each_node(root, skip_nested_scopes: true) do |node|
        ivars << node.children[0] if node.type == :ivar || node.type == :ivasgn
      end
    end

    def extract_mixins(node, type)
      return [] unless node.is_a?(AST::Node)

      mixins = []
      nodes = node.type == :begin ? node.children : [ node ]

      nodes.each do |child|
        next unless child.is_a?(AST::Node) && child.type == :send
        next unless child.children[0].nil? && child.children[1] == type

        child.children[2..].each do |arg|
          name = const_name(arg)
          mixins << name if name
        end
      end

      mixins
    end

    def const_name(node)
      return nil unless node.is_a?(AST::Node)

      case node.type
      when :const
        parent = const_name(node.children[0])
        name = node.children[1].to_s
        parent ? "#{parent}::#{name}" : name
      when :self
        "self"
      else
        nil
      end
    end

    def full_name(node, namespace)
      name = const_name(node)
      namespace.any? ? "#{namespace.join('::')}::#{name}" : name
    end

    def own_lines(node, body, source_lines)
      expr = node.loc&.expression
      return source_lines unless expr

      nested = nested_scope_ranges(body)
      (expr.line..expr.last_line).filter_map do |number|
        source_lines[number - 1] unless nested.any? { |range| range.cover?(number) }
      end
    end

    def nested_scope_ranges(body)
      return [] unless body.is_a?(AST::Node)

      ranges = []
      stack = [ body ]
      until stack.empty?
        current = stack.pop
        next unless current.is_a?(AST::Node)

        if NESTED_SCOPES.include?(current.type)
          expr = current.loc&.expression
          ranges << (expr.line..expr.last_line) if expr
        else
          stack.concat(current.children)
        end
      end
      ranges
    end
  end
end
