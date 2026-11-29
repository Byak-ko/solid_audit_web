namespace :research do
  namespace :iq_sensitivity do
    base = -> { Rails.root.join("research", "iq_sensitivity") }

    desc "Run every project in projects.yml through the pipeline (no AI) and freeze the dataset. " \
         "ONLY=pundit,devise re-collects a subset; OWNER=email assigns the analyses to your account."
    task collect: :environment do
      Research::Collector.new(
        manifest_path: ENV.fetch("MANIFEST", base.call.join("projects.yml").to_s),
        out_dir: base.call.join("data"),
        owner_email: ENV["OWNER"],
        only: ENV["ONLY"]
      ).call
    end

    desc "Compute the sensitivity experiment from data/dataset.json into results/. SEED, SAMPLES, KAPPA, BOOTSTRAP override defaults."
    task analyze: :environment do
      dataset = JSON.parse(base.call.join("data", "dataset.json").read)
      result = Research::IqSensitivity.new(
        dataset,
        seed: ENV.fetch("SEED", 20260930).to_i,
        samples: ENV.fetch("SAMPLES", 10_000).to_i,
        kappa: ENV.fetch("KAPPA", 50).to_f,
        bootstrap: ENV.fetch("BOOTSTRAP", 2_000).to_i
      ).call
      out = Research::IqSensitivityReport.new(result, base.call.join("results")).write
      puts "Results → #{out}"
      puts "Summary → #{out.join('summary.md')}"
    end

    desc "collect + analyze"
    task all: %i[collect analyze]
  end
end
