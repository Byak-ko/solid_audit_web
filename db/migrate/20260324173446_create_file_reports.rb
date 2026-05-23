class CreateFileReports < ActiveRecord::Migration[8.1]
  def change
    create_table :file_reports do |t|
      t.references :analysis, null: false, foreign_key: true
      t.string :file_path
      t.integer :loc
      t.integer :wmc
      t.integer :cbo
      t.integer :lcom4
      t.integer :dit
      t.integer :rfc
      t.integer :debt_minutes
      t.integer :violations_count
      t.float :debt_score

      t.timestamps
    end
  end
end
