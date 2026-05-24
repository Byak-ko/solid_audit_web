class AddExtendedFeaturesToAnalyses < ActiveRecord::Migration[8.1]
  def change
    change_column_null :analyses, :github_url, true

    add_column :analyses, :source_kind, :string, default: "git", null: false
    add_column :analyses, :upload_filename, :string
    add_column :analyses, :security_score, :integer
    add_column :analyses, :security_rating, :string
    add_column :analyses, :iso25010, :jsonb, default: {}, null: false
    add_column :analyses, :improvement_report, :jsonb, default: {}, null: false

    create_table :security_findings do |t|
      t.references :file_report, null: false, foreign_key: true
      t.string :kind, null: false
      t.integer :severity, null: false, default: 0
      t.integer :line
      t.string :class_name
      t.text :description, null: false
      t.text :recommendation

      t.timestamps
    end

    add_index :security_findings, :kind
    add_index :security_findings, :severity
  end
end
