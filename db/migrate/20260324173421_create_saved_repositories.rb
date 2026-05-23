class CreateSavedRepositories < ActiveRecord::Migration[8.1]
  def change
    create_table :saved_repositories do |t|
      t.references :user, null: false, foreign_key: true
      t.string :github_url
      t.string :name
      t.datetime :last_analyzed_at

      t.timestamps
    end
  end
end
