require "parser/current"

module Parser
  class FileParser
    ParsedClass = Data.define(
      :name, :superclass, :file_path,
      :methods, :instance_variables, :includes, :extends,
      :class_body_node, :source_lines,
      :kind  # :class or :module — used to tailor metric checks (e.g. LCOM4 is inapplicable for modules)
    )

    ParsedMethod = Data.define(:name, :node, :visibility)

    def initialize(file_path)
      @file_path = file_path
      @source = File.read(file_path)
    end

    def call
      buffer = ::Parser::Source::Buffer.new(@file_path, source: @source)
      parser = ::Parser::CurrentRuby.new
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
          source_lines: node_lines(node, source_lines),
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
            source_lines: node_lines(node, source_lines),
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

    def extract_methods(node)
      return [] unless node.is_a?(AST::Node)

      methods = []
      current_visibility = :public

      if node.type == :begin
        node.children.each do |child|
          next unless child.is_a?(AST::Node)

          case child.type
          when :send
            if [ :public, :private, :protected ].include?(child.children[1]) && child.children[0].nil?
              current_visibility = child.children[1]
            end
          when :def
            methods << ParsedMethod.new(
              name: child.children[0],
              node: child,
              visibility: current_visibility
            )
          end
        end
      elsif node.type == :def
        methods << ParsedMethod.new(
          name: node.children[0],
          node: node,
          visibility: :public
        )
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
      AstBoundedWalk.each_node(root) do |node|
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

    # Return only the lines that belong to this class/module node (1-based, inclusive).
    # Falls back to the full file if the parser didn't attach location info.
    def node_lines(node, source_lines)
      expr = node.loc&.expression
      return source_lines unless expr

      source_lines[expr.line - 1...expr.last_line] || source_lines
    end
  end
end
