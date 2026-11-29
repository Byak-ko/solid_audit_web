class AnalysisRunner
  PROGRESS_INTERVAL_SECONDS = 0.5

  def initialize(analysis)
    @analysis = analysis
    @total_files = 0
    @violations_found = 0
    @raw_violation_count = 0
    @skipped_classes = 0
    @security_counts = { critical: 0, high: 0, medium: 0 }
    @file_loc = {}
    @last_progress_at = nil
  end

  def call
    fetcher = SourceFetcher.for(@analysis)
    @fetcher = fetcher

    begin
      update_step("cloning")
      Rails.logger.info "[AnalysisRunner] Step 1/7: Acquiring source (#{@analysis.source_kind}) for #{@analysis.display_source} | mem=#{memory_mb}MB"
      files = fetcher.call
      @total_files = files.size
      @analysis.update_columns(commit_sha: fetcher.commit_sha) if fetcher.commit_sha
      Rails.logger.info "[AnalysisRunner] Source acquisition complete: #{@total_files} Ruby files found | mem=#{memory_mb}MB"

      update_step("parsing")
      Rails.logger.info "[AnalysisRunner] Step 2/7: Parsing #{@total_files} files | mem=#{memory_mb}MB"
      all_parsed = parse_all_files(files)
      Rails.logger.info "[AnalysisRunner] Parsing complete: #{all_parsed.size} class/module definitions extracted | mem=#{memory_mb}MB"

      update_step("metrics")
      Rails.logger.info "[AnalysisRunner] Step 3/7: Calculating metrics | mem=#{memory_mb}MB"
      update_step("violations")
      Rails.logger.info "[AnalysisRunner] Step 4/7: Detecting SOLID violations | mem=#{memory_mb}MB"
      file_results = analyze_classes(all_parsed)
      Rails.logger.info "[AnalysisRunner] Violations complete: #{@violations_found} violations found, #{@skipped_classes} classes skipped | mem=#{memory_mb}MB"

      update_step("security")
      Rails.logger.info "[AnalysisRunner] Step 5/7: Scanning for security issues | mem=#{memory_mb}MB"
      total_security = file_results.sum { |f| f[:security_findings].size }
      Rails.logger.info "[AnalysisRunner] Security scan complete: #{total_security} findings (#{@security_counts.inspect}) | mem=#{memory_mb}MB"

      update_step("debt")
      Rails.logger.info "[AnalysisRunner] Step 6/7: Calculating technical debt | mem=#{memory_mb}MB"
      project_summary = Debt::DebtCalculator.new(file_results).call
      save_results(file_results, project_summary)

      update_step("quality")
      Rails.logger.info "[AnalysisRunner] Step 7/7: Building quality profile, methodologies, and improvement report | mem=#{memory_mb}MB"
      build_quality_outputs(all_parsed)

      Rails.logger.info "[AnalysisRunner] Complete: #{@analysis.total_files} files, #{@analysis.total_violations} violations, TDR=#{@analysis.tdr_percent}%, Rating=#{@analysis.rating} | mem=#{memory_mb}MB"
      @analysis
    ensure
      fetcher.cleanup
    end
  end

  private

  def memory_mb
    kb = File.read("/proc/#{Process.pid}/status").match(/VmRSS:\s+(\d+)/)[1].to_i
    (kb / 1024.0).round(1)
  rescue
    -1
  end

  def update_step(step)
    @analysis.update_columns(current_step: step)
    broadcast_progress
  end

  def update_file_progress(index, file_path)
    @analysis.update_columns(
      files_processed: index,
      current_file: file_path,
      total_violations: @raw_violation_count
    )
    broadcast_progress
  end

  def broadcast_progress
    # Suppress ActionCable "Broadcasting…" / Turbo "transmitting…" and view "Rendered…" noise during replace.
    Rails.logger.silence(Logger::WARN) do
      Turbo::StreamsChannel.broadcast_replace_to(
        "analysis_#{@analysis.id}",
        target: "analysis_progress",
        partial: "analyses/progress",
        locals: { analysis: @analysis }
      )
    end
  rescue => e
    Rails.logger.warn "[AnalysisRunner] Broadcast failed: #{e.message}"
  end

  def report_progress(pos, file_path, force: false)
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    return unless force || @last_progress_at.nil? || now - @last_progress_at >= PROGRESS_INTERVAL_SECONDS

    @last_progress_at = now
    update_file_progress(pos, file_path)
  end

  def parse_all_files(files)
    parsed = []
    files.each_with_index do |file_path, index|
      pos = index + 1
      rel = relative_path(file_path)
      Rails.logger.debug { "[AnalysisRunner] Parsing file #{pos}/#{@total_files}: #{rel}" }
      report_progress(pos, rel)

      begin
        parser = ::Parser::FileParser.new(file_path)
        result = parser.call
        @file_loc[file_path] = Metrics::LocMetric.count(parser.source.lines) if result.any?
        parsed.concat(result)
      rescue StandardError, SystemStackError => e
        Rails.logger.warn "[AnalysisRunner] Failed to parse #{rel}: #{e.class}: #{e.message}"
      end
    end
    report_progress(@total_files, nil, force: true)
    parsed
  end

  def analyze_classes(all_parsed)
    files_by_path = all_parsed.group_by(&:file_path)
    total_unique_files = files_by_path.size

    violation_counts = Hash.new(0)
    preliminary_results = []
    # One map for the whole run — DitMetric used to rebuild this per class (O(N²) over the repo).
    class_map = all_parsed.each_with_object({}) { |c, h| h[c.name] = c }

    files_by_path.each_with_index do |(file_path, classes), index|
      pos = index + 1
      rel = relative_path(file_path)
      file_t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      if (pos % 50).zero? || pos == total_unique_files
        Rails.logger.info "[AnalysisRunner] #{pos}/#{total_unique_files} files analysed | mem=#{memory_mb}MB"
      end

      report_progress(pos, rel, force: pos == total_unique_files)

      file_violations = []
      file_security = []
      file_metrics = {
        loc: 0, wmc: 0, cbo: 0, lcom4: 0, dit: 0, rfc: 0, avg_cc: 1.0,
        halstead_volume: 0.0, halstead_difficulty: 0.0,
        halstead_effort: 0.0, halstead_bugs: 0.0
      }
      file_operators = Hash.new(0)
      file_operands  = Hash.new(0)
      cc_samples = []

      classes.each do |parsed_class|
        begin
          metrics = Metrics::MetricsCollector.new(parsed_class, class_map: class_map).call

          file_metrics[:loc] = [ file_metrics[:loc], metrics[:loc] ].max unless @file_loc.key?(file_path)
          file_metrics[:wmc] += metrics[:wmc]
          file_metrics[:cbo] = [ file_metrics[:cbo], metrics[:cbo] ].max
          file_metrics[:lcom4] = [ file_metrics[:lcom4], metrics[:lcom4] ].max
          file_metrics[:dit] = [ file_metrics[:dit], metrics[:dit] ].max
          file_metrics[:rfc] += metrics[:rfc]
          cc_samples << metrics[:avg_cc] if metrics[:avg_cc]

          halstead = Metrics::HalsteadMetric.new(parsed_class).call
          halstead[:operators].each { |k, v| file_operators[k] += v }
          halstead[:operands].each  { |k, v| file_operands[k]  += v }

          violations = run_analyzers(parsed_class, metrics, class_map)
          violations.each { |v| violation_counts[v[:principle]] += 1 }
          @raw_violation_count += violations.size
          file_violations.concat(violations)

          findings = SecurityAnalyzer.new(parsed_class).call
          findings.each { |f| @security_counts[f[:severity].to_sym] += 1 }
          file_security.concat(findings)
        rescue StandardError, SystemStackError => e
          @skipped_classes += 1
          Rails.logger.warn "[AnalysisRunner] Skipping #{parsed_class.name} in #{rel}: #{e.class}: #{e.message}"
        end
      end

      file_halstead = aggregate_halstead(file_operators, file_operands)
      file_metrics[:halstead_volume]     = file_halstead[:volume]
      file_metrics[:halstead_difficulty] = file_halstead[:difficulty]
      file_metrics[:halstead_effort]     = file_halstead[:effort]
      file_metrics[:halstead_bugs]       = file_halstead[:bugs]

      file_metrics[:loc] = @file_loc[file_path] if @file_loc.key?(file_path)
      file_metrics[:avg_cc] = cc_samples.empty? ? 1.0 : cc_samples.sum.to_f / cc_samples.size
      file_metrics[:mi] = Metrics::MaintainabilityIndexMetric.call(
        volume: file_halstead[:volume], avg_cc: file_metrics[:avg_cc], loc: file_metrics[:loc]
      )

      file_elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - file_t0
      Rails.logger.debug { "[AnalysisRunner] done #{rel} #{file_elapsed.round(2)}s" }

      preliminary_results << {
        file_path: rel,
        metrics: file_metrics,
        raw_violations: file_violations,
        security_findings: file_security
      }
    end

    Rails.logger.info "[AnalysisRunner] All #{total_unique_files} files analyzed, scoring violations | mem=#{memory_mb}MB"

    @analysis.update_columns(
      files_processed: total_unique_files,
      current_file: "Scoring violations and technical debt…"
    )
    broadcast_progress

    project_stats = { violation_counts: violation_counts }
    scoring_total = preliminary_results.size

    preliminary_results.map.with_index do |result, i|
      spos = i + 1
      if spos == 1 || spos == scoring_total || (spos % 50).zero?
        Rails.logger.info "[AnalysisRunner] Scoring #{spos}/#{scoring_total} file debts | mem=#{memory_mb}MB"
      end

      scored = Debt::DebtCalculator.score_violations(
        result[:raw_violations], result[:metrics], project_stats: project_stats
      )
      debt_minutes = scored.sum { |v| v[:remediation_minutes] }
      @violations_found += scored.size

      {
        file_path: result[:file_path],
        metrics: result[:metrics],
        violations: scored,
        security_findings: result[:security_findings],
        debt_minutes: debt_minutes,
        debt_score: debt_minutes.to_f
      }
    end.tap do
      Rails.logger.info "[AnalysisRunner] Scoring complete for #{scoring_total} files | mem=#{memory_mb}MB"
    end
  end

  def aggregate_halstead(operators, operands)
    n1 = operators.size
    n2 = operands.size
    total_n1 = operators.values.sum
    total_n2 = operands.values.sum

    vocabulary = n1 + n2
    length     = total_n1 + total_n2
    volume     = vocabulary > 1 ? length * Math.log2(vocabulary) : 0.0
    difficulty = n2 > 0 ? (n1 / 2.0) * (total_n2.to_f / n2) : 0.0
    effort     = difficulty * volume
    bugs       = volume / 3000.0

    {
      volume:     volume.round(2),
      difficulty: difficulty.round(2),
      effort:     effort.round(2),
      bugs:       bugs.round(3)
    }
  end

  def run_analyzers(parsed_class, metrics, class_map)
    [
      Analyzers::SrpAnalyzer.new(parsed_class, metrics),
      Analyzers::OcpAnalyzer.new(parsed_class, metrics),
      Analyzers::LspAnalyzer.new(parsed_class, metrics, class_map: class_map),
      Analyzers::IspAnalyzer.new(parsed_class, metrics, class_map: class_map),
      Analyzers::DipAnalyzer.new(parsed_class, metrics)
    ].flat_map(&:call)
  end

  def save_results(file_results, project_summary)
    Rails.logger.info "[AnalysisRunner] Saving results: #{file_results.size} file reports | mem=#{memory_mb}MB"

    security_score, security_rating = compute_security_grade

    ActiveRecord::Base.transaction do
      @analysis.update!(
        tdr_percent: project_summary[:tdr_percent],
        total_debt_minutes: project_summary[:total_debt_minutes],
        rating: project_summary[:rating],
        total_files: project_summary[:total_files],
        total_violations: project_summary[:total_violations],
        security_score: security_score,
        security_rating: security_rating
      )

      file_results.each do |fr|
        file_report = @analysis.file_reports.create!(
          file_path: fr[:file_path],
          loc: fr[:metrics][:loc],
          wmc: fr[:metrics][:wmc],
          cbo: fr[:metrics][:cbo],
          lcom4: fr[:metrics][:lcom4],
          dit: fr[:metrics][:dit],
          rfc: fr[:metrics][:rfc],
          avg_cc: fr[:metrics][:avg_cc].round(2),
          debt_minutes: fr[:debt_minutes],
          violations_count: fr[:violations].size,
          debt_score: fr[:debt_score],
          mi: fr[:metrics][:mi],
          halstead_volume: fr[:metrics][:halstead_volume],
          halstead_difficulty: fr[:metrics][:halstead_difficulty],
          halstead_effort: fr[:metrics][:halstead_effort],
          halstead_bugs: fr[:metrics][:halstead_bugs]
        )

        unless fr[:violations].empty?
          violation_records = fr[:violations].map do |v|
            {
              file_report_id: file_report.id,
              principle: v[:principle],
              class_name: v[:class_name],
              description: v[:description],
              remediation_minutes: v[:remediation_minutes],
              severity: Violation.severities[v[:severity].to_s],
              created_at: Time.current,
              updated_at: Time.current
            }
          end
          Violation.insert_all!(violation_records)
        end

        next if fr[:security_findings].blank?

        finding_records = fr[:security_findings].map do |f|
          {
            file_report_id: file_report.id,
            kind: f[:kind],
            severity: SecurityFinding.severities[f[:severity].to_s],
            line: f[:line],
            class_name: f[:class_name],
            description: f[:description],
            recommendation: f[:recommendation],
            created_at: Time.current,
            updated_at: Time.current
          }
        end
        SecurityFinding.insert_all!(finding_records)
      end
    end
    Rails.logger.info "[AnalysisRunner] Results saved to DB | mem=#{memory_mb}MB"
  end

  def compute_security_grade
    score = Quality::ComponentScores.security(@security_counts)
    [ score, Quality::ComponentScores.security_rating(score) ]
  end

  def build_quality_outputs(all_parsed)
    mood = Quality::MoodCalculator.new(all_parsed).call
    Quality::MethodologyComparison.new(@analysis, mood: mood).call

    # Combine the now-normalised methodologies + security into one composite.
    Quality::UnifiedQualityScore.new(@analysis).call

    profile = Quality::Iso25010Profile.new(@analysis).call
    report = Quality::ImprovementReport.new(@analysis).call
    @analysis.update!(iso25010: profile, improvement_report: report)
  rescue => e
    Rails.logger.error "[AnalysisRunner] Failed to build quality outputs: #{e.class}: #{e.message}"
    Rails.logger.error e.backtrace&.first(5)&.join("\n")
  end

  def relative_path(file_path)
    @fetcher.relative_path(file_path)
  end
end
