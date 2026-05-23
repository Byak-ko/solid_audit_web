class CreateAnalyses < ActiveRecord::Migration[8.1]
  def change
    create_table :analyses do |t|
      t.references :user, null: true, foreign_key: true
      t.string :github_url, null: false
      t.string :project_name
      t.integer :status, default: 0, null: false
      t.string :rating
      t.float :tdr_percent
      t.integer :total_debt_minutes
      t.integer :total_files
      t.integer :total_violations
      t.text :ai_summary
      t.text :error_message

      t.timestamps
    end
  end
end
