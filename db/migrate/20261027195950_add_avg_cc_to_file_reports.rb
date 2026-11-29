class AddAvgCcToFileReports < ActiveRecord::Migration[8.1]
  def change
    add_column :file_reports, :avg_cc, :float
  end
end
