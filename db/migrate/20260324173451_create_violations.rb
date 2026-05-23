class CreateViolations < ActiveRecord::Migration[8.1]
  def change
    create_table :violations do |t|
      t.references :file_report, null: false, foreign_key: true
      t.string :principle
      t.string :class_name
      t.text :description
      t.integer :remediation_minutes
      t.integer :severity
      t.text :ai_suggestion

      t.timestamps
    end
  end
end
