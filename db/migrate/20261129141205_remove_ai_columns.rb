class RemoveAiColumns < ActiveRecord::Migration[8.1]
  def change
    remove_column :analyses, :ai_summary, :text
    remove_column :violations, :ai_suggestion, :text
  end
end
