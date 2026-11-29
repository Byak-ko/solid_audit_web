class CreateExperiments < ActiveRecord::Migration[8.1]
  def change
    create_table :experiments do |t|
      t.references :user, null: false, foreign_key: true
      t.string :name, null: false
      t.integer :status, null: false, default: 0
      t.string :source, null: false, default: "collected"
      t.jsonb :projects, null: false, default: []
      t.jsonb :settings, null: false, default: {}
      t.jsonb :dataset
      t.jsonb :results
      t.jsonb :failures, null: false, default: []
      t.integer :projects_done, null: false, default: 0
      t.string :current_project
      t.text :error_message
      t.datetime :started_at
      t.datetime :finished_at
      t.timestamps
    end
    add_index :experiments, [ :user_id, :created_at ]
  end
end
