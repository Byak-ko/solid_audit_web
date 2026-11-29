class AddCommitTrackingToAnalyses < ActiveRecord::Migration[8.1]
  def change
    add_column :analyses, :git_ref, :string
    add_column :analyses, :commit_sha, :string
  end
end
