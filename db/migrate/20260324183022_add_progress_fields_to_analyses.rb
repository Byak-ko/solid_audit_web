class AddProgressFieldsToAnalyses < ActiveRecord::Migration[8.1]
  def change
    add_column :analyses, :current_step, :string
    add_column :analyses, :files_processed, :integer, default: 0
    add_column :analyses, :current_file, :string
  end
end
