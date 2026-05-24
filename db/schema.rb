# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_05_24_131810) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "analyses", force: :cascade do |t|
    t.text "ai_summary"
    t.datetime "created_at", null: false
    t.string "current_file"
    t.string "current_step"
    t.text "error_message"
    t.integer "files_processed", default: 0
    t.string "github_url"
    t.jsonb "improvement_report", default: {}, null: false
    t.jsonb "iso25010", default: {}, null: false
    t.string "project_name"
    t.string "rating"
    t.string "security_rating"
    t.integer "security_score"
    t.string "source_kind", default: "git", null: false
    t.integer "status", default: 0, null: false
    t.float "tdr_percent"
    t.integer "total_debt_minutes"
    t.integer "total_files"
    t.integer "total_violations"
    t.datetime "updated_at", null: false
    t.string "upload_filename"
    t.bigint "user_id"
    t.index ["user_id"], name: "index_analyses_on_user_id"
  end

  create_table "file_reports", force: :cascade do |t|
    t.bigint "analysis_id", null: false
    t.integer "cbo"
    t.datetime "created_at", null: false
    t.integer "debt_minutes"
    t.float "debt_score"
    t.integer "dit"
    t.string "file_path"
    t.integer "lcom4"
    t.integer "loc"
    t.integer "rfc"
    t.datetime "updated_at", null: false
    t.integer "violations_count"
    t.integer "wmc"
    t.index ["analysis_id"], name: "index_file_reports_on_analysis_id"
  end

  create_table "saved_repositories", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "github_url"
    t.datetime "last_analyzed_at"
    t.string "name"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["user_id"], name: "index_saved_repositories_on_user_id"
  end

  create_table "security_findings", force: :cascade do |t|
    t.string "class_name"
    t.datetime "created_at", null: false
    t.text "description", null: false
    t.bigint "file_report_id", null: false
    t.string "kind", null: false
    t.integer "line"
    t.text "recommendation"
    t.integer "severity", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["file_report_id"], name: "index_security_findings_on_file_report_id"
    t.index ["kind"], name: "index_security_findings_on_kind"
    t.index ["severity"], name: "index_security_findings_on_severity"
  end

  create_table "users", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  create_table "violations", force: :cascade do |t|
    t.text "ai_suggestion"
    t.string "class_name"
    t.datetime "created_at", null: false
    t.text "description"
    t.bigint "file_report_id", null: false
    t.string "principle"
    t.integer "remediation_minutes"
    t.integer "severity"
    t.datetime "updated_at", null: false
    t.index ["file_report_id"], name: "index_violations_on_file_report_id"
  end

  add_foreign_key "analyses", "users"
  add_foreign_key "file_reports", "analyses"
  add_foreign_key "saved_repositories", "users"
  add_foreign_key "security_findings", "file_reports"
  add_foreign_key "violations", "file_reports"
end
