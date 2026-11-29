# Walks a parsed class/module body looking for common Ruby security smells.
# Each finding is a Hash describing a single problem; the runner is responsible
# for converting them into SecurityFinding records.
class SecurityAnalyzer
  SECRET_NAME = /(password|secret|api_key|token|private_key)/i

  DANGEROUS_METHODS = {
    eval:   { severity: :critical, description: "Use of eval() executes arbitrary Ruby code." },
    system: { severity: :high,     description: "system() runs an external shell command." },
    exec:   { severity: :high,     description: "exec() replaces the current process with a shell command." },
    open:   { severity: :medium,   description: "Kernel#open can execute commands when the path starts with '|'." }
  }.freeze

  SQL_METHODS = %i[where find_by_sql].freeze

  MASS_ASSIGN_METHODS = %i[update update_attributes new create assign_attributes].freeze

  RECOMMENDATIONS = {
    hardcoded_secret:  "Move the value to Rails credentials, ENV, or a secrets manager. Never commit secrets to source control.",
    dangerous_method:  "Avoid runtime code/shell evaluation. If unavoidable, validate and whitelist inputs and prefer safer APIs (e.g. Open3, IO.popen with arrays).",
    sql_injection:     "Use parameterized queries: where(\"name = ?\", value) or where(name: value). Never interpolate user input into SQL.",
    mass_assignment:   "Use strong parameters: params.require(:model).permit(:allowed_attribute_one, :allowed_attribute_two)."
  }.freeze

  def initialize(parsed_class)
    @parsed_class = parsed_class
  end

  def call
    findings = []
    body = @parsed_class.class_body_node
    return findings unless body.is_a?(AST::Node)

    AstBoundedWalk.each_node(body, skip_nested_scopes: true) do |node|
      case node.type
      when :lvasgn, :ivasgn, :cvasgn, :gvasgn
        check_secret_assignment(node, findings)
      when :send
        check_send(node, findings)
      when :xstr
        push_finding(findings,
          kind: :dangerous_method,
          severity: :high,
          node: node,
          description: "Backtick command execution (`...`) runs an external shell."
        )
      end
    end

    findings
  end

  private

  def check_secret_assignment(node, findings)
    name = node.children[0].to_s
    return unless name.match?(SECRET_NAME)

    rhs = node.children.last
    return unless string_literal?(rhs)

    push_finding(findings,
      kind: :hardcoded_secret,
      severity: :critical,
      node: node,
      description: "Hardcoded secret in `#{name}` (string literal assigned to a sensitive name)."
    )
  end

  def check_send(node, findings)
    receiver, method_name, *args = *node

    if (info = DANGEROUS_METHODS[method_name]) && (receiver.nil? || receiver.is_a?(AST::Node) && receiver.type == :self)
      push_finding(findings,
        kind: :dangerous_method,
        severity: info[:severity],
        node: node,
        description: info[:description]
      )
      return
    end

    if method_name == :send && (receiver.nil? || receiver_is_self_or_local?(receiver))
      first = args.first
      if first && !literal_symbol_or_string?(first)
        push_finding(findings,
          kind: :dangerous_method,
          severity: :high,
          node: node,
          description: "send() invoked with a dynamic method name — can call private/internal methods."
        )
        return
      end
    end

    if SQL_METHODS.include?(method_name)
      first = args.first
      if first && interpolated_or_concatenated_string?(first)
        push_finding(findings,
          kind: :sql_injection,
          severity: :high,
          node: node,
          description: "`#{method_name}` called with an interpolated string — potential SQL injection."
        )
        return
      end
    end

    if MASS_ASSIGN_METHODS.include?(method_name)
      args.each do |arg|
        next unless raw_params?(arg)

        push_finding(findings,
          kind: :mass_assignment,
          severity: :medium,
          node: node,
          description: "`#{method_name}` called with raw `params` — bypasses strong parameters."
        )
        break
      end
    end
  end

  def push_finding(findings, kind:, severity:, node:, description:)
    findings << {
      kind: kind.to_s,
      severity: severity.to_s,
      line: node.loc&.line || 1,
      class_name: @parsed_class.name,
      description: description,
      recommendation: RECOMMENDATIONS[kind]
    }
  end

  def string_literal?(node)
    return false unless node.is_a?(AST::Node)
    return !node.children[0].to_s.empty? if node.type == :str
    if node.type == :dstr
      return node.children.all? { |c| c.is_a?(AST::Node) && c.type == :str }
    end
    false
  end

  def receiver_is_self_or_local?(node)
    return true if node.is_a?(AST::Node) && node.type == :self
    false
  end

  def literal_symbol_or_string?(node)
    return false unless node.is_a?(AST::Node)
    %i[sym str].include?(node.type)
  end

  def interpolated_or_concatenated_string?(node)
    return false unless node.is_a?(AST::Node)
    return true if node.type == :dstr
    if node.type == :send && node.children[1] == :+
      receiver = node.children[0]
      return true if receiver.is_a?(AST::Node) && (receiver.type == :str || receiver.type == :dstr)
    end
    false
  end

  # Detects an argument expression that ultimately references `params`
  # without going through `.permit` or `.require` (strong-parameter pattern).
  def raw_params?(node)
    return false unless node.is_a?(AST::Node)
    return false if sanitized_params?(node)
    contains_params_call?(node)
  end

  def sanitized_params?(node)
    AstBoundedWalk.each_node(node, max_steps: 200).any? do |n|
      n.type == :send && %i[permit require].include?(n.children[1])
    end
  end

  def contains_params_call?(node)
    AstBoundedWalk.each_node(node, max_steps: 200).any? { |n| params_call?(n) }
  end

  def params_call?(node)
    return false unless node.is_a?(AST::Node)
    node.type == :send && node.children[0].nil? && node.children[1] == :params
  end
end
