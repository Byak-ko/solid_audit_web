module Metrics
  # Halstead software-science metrics computed from the AST of one parsed class.
  # Operators are recognised by node type or by a known operator-method name on
  # `:send`/`:op_asgn`/etc. nodes; operands are literals and identifier names.
  #
  # Per-file aggregation happens in AnalysisRunner: N1/N2 are summed, n1/n2 use
  # set-union (so the same operator across multiple classes counts once).
  class HalsteadMetric
    OPERATOR_NODES = %i[
      if unless case when while until for rescue
      and or not defined? return yield next break redo retry
      op_asgn and_asgn or_asgn
      lvasgn ivasgn cvasgn gvasgn casgn masgn
      block lambda
    ].freeze

    OPERATOR_METHODS = %i[
      + - * / % ** == != < <= > >= <=> << >> & | ^ ~ ! && || === =~
      [] []=
    ].freeze

    OPERAND_LITERAL_NODES = %i[int float str sym true false nil].freeze
    OPERAND_IDENT_NODES   = %i[lvar ivar cvar gvar const arg blockarg].freeze

    def initialize(parsed_class)
      @parsed_class = parsed_class
    end

    def call
      operators = Hash.new(0)
      operands  = Hash.new(0)

      body = @parsed_class.class_body_node
      return blank_result unless body.is_a?(AST::Node)

      AstBoundedWalk.each_node(body, skip_nested_scopes: true) do |node|
        record_operator(node, operators)
        record_operand(node, operands)
      end

      n1 = operators.size
      n2 = operands.size
      total_n1 = operators.values.sum
      total_n2 = operands.values.sum

      vocabulary = n1 + n2
      length     = total_n1 + total_n2
      volume     = vocabulary > 1 ? length * Math.log2(vocabulary) : 0.0
      difficulty = n2 > 0 ? (n1 / 2.0) * (total_n2.to_f / n2) : 0.0
      effort     = difficulty * volume
      bugs       = (volume / 3000.0)

      {
        operators: operators,
        operands:  operands,
        n1: n1, n2: n2,
        N1: total_n1, N2: total_n2,
        vocabulary: vocabulary,
        length: length,
        volume: volume.round(2),
        difficulty: difficulty.round(2),
        effort: effort.round(2),
        bugs: bugs.round(3)
      }
    end

    private

    def blank_result
      {
        operators: {}, operands: {},
        n1: 0, n2: 0, N1: 0, N2: 0,
        vocabulary: 0, length: 0,
        volume: 0.0, difficulty: 0.0, effort: 0.0, bugs: 0.0
      }
    end

    def record_operator(node, operators)
      key = operator_key(node)
      operators[key] += 1 if key
    end

    def operator_key(node)
      return node.type if OPERATOR_NODES.include?(node.type)
      if node.type == :send
        method_name = node.children[1]
        return method_name if OPERATOR_METHODS.include?(method_name)
      end
      nil
    end

    def record_operand(node, operands)
      key = operand_key(node)
      operands[key] += 1 if key
    end

    def operand_key(node)
      case node.type
      when *OPERAND_LITERAL_NODES
        # First child is the literal value (or absent for true/false/nil).
        value = node.children[0]
        [ node.type, value.is_a?(Float) ? value.round(6) : value ]
      when *OPERAND_IDENT_NODES
        [ node.type, node.children[0] ]
      end
    end
  end
end
