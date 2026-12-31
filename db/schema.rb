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

ActiveRecord::Schema[8.1].define(version: 2027_01_01_000000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "albums", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "image_url"
    t.string "name", null: false
    t.string "release_date"
    t.string "spotify_album_id", null: false
    t.datetime "updated_at", null: false
    t.index ["spotify_album_id"], name: "index_albums_on_spotify_album_id", unique: true
  end

  create_table "anime_series", force: :cascade do |t|
    t.string "annict_series_id"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.string "name_en"
    t.datetime "updated_at", null: false
    t.index ["annict_series_id"], name: "index_anime_series_on_annict_series_id", unique: true
  end

  create_table "anime_songs", force: :cascade do |t|
    t.bigint "anime_id", null: false
    t.datetime "created_at", null: false
    t.bigint "song_id", null: false
    t.integer "song_type", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["anime_id", "song_id"], name: "index_anime_songs_on_anime_id_and_song_id", unique: true
    t.index ["anime_id"], name: "index_anime_songs_on_anime_id"
    t.index ["song_id"], name: "index_anime_songs_on_song_id"
  end

  create_table "animes", force: :cascade do |t|
    t.bigint "anime_series_id"
    t.string "annict_id"
    t.datetime "cover_image_attempted_at"
    t.string "cover_image_url"
    t.datetime "created_at", null: false
    t.integer "media_type", default: 0, null: false
    t.string "official_site_url"
    t.string "season"
    t.integer "series_order"
    t.integer "status", default: 0, null: false
    t.string "title", null: false
    t.string "title_en"
    t.datetime "updated_at", null: false
    t.integer "watchers_count", default: 0, null: false
    t.string "wikipedia_url"
    t.index ["anime_series_id"], name: "index_animes_on_anime_series_id"
    t.index ["annict_id"], name: "index_animes_on_annict_id", unique: true
  end

  create_table "artist_relations", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "from_artist_id", null: false
    t.integer "relation_type", null: false
    t.bigint "to_artist_id", null: false
    t.datetime "updated_at", null: false
    t.index ["from_artist_id", "to_artist_id", "relation_type"], name: "index_artist_relations_unique", unique: true
    t.index ["from_artist_id"], name: "index_artist_relations_on_from_artist_id"
    t.index ["to_artist_id"], name: "index_artist_relations_on_to_artist_id"
  end

  create_table "artists", force: :cascade do |t|
    t.bigint "anime_id"
    t.integer "artist_type", default: 0, null: false
    t.datetime "created_at", null: false
    t.bigint "created_by_user_id"
    t.string "image_url"
    t.string "name", null: false
    t.string "name_kana"
    t.string "normalized_name", null: false
    t.string "normalized_name_kana"
    t.string "spotify_artist_id"
    t.datetime "updated_at", null: false
    t.bigint "updated_by_user_id"
    t.datetime "classified_at"
    t.index ["anime_id"], name: "index_artists_on_anime_id"
    t.index ["created_by_user_id"], name: "index_artists_on_created_by_user_id"
    t.index ["normalized_name"], name: "index_artists_on_normalized_name"
    t.index ["normalized_name_kana"], name: "index_artists_on_normalized_name_kana"
    t.index ["spotify_artist_id"], name: "index_artists_on_spotify_artist_id", unique: true
    t.index ["updated_by_user_id"], name: "index_artists_on_updated_by_user_id"
  end

  create_table "attribution_decisions", force: :cascade do |t|
    t.bigint "attribution_request_id", null: false
    t.bigint "song_id", null: false
    t.bigint "anime_series_id", null: false
    t.bigint "from_anime_id"
    t.integer "from_song_type"
    t.string "result", default: "pending", null: false
    t.jsonb "to_entries", default: [], null: false
    t.text "reason"
    t.text "evidence"
    t.datetime "decided_at"
    t.bigint "created_by_user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["attribution_request_id"], name: "index_attribution_decisions_on_attribution_request_id"
    t.index ["created_by_user_id"], name: "index_attribution_decisions_on_created_by_user_id"
    t.index ["result"], name: "index_attribution_decisions_on_result"
    t.index ["song_id", "anime_series_id"], name: "index_attribution_decisions_on_song_id_and_anime_series_id"
  end

  create_table "attribution_requests", force: :cascade do |t|
    t.bigint "data_check_run_id"
    t.bigint "anime_series_id", null: false
    t.string "status", default: "pending", null: false
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["anime_series_id"], name: "index_attribution_requests_on_anime_series_id"
    t.index ["data_check_run_id"], name: "index_attribution_requests_on_data_check_run_id"
    t.index ["status"], name: "index_attribution_requests_on_status"
  end

  create_table "crawl_requests", force: :cascade do |t|
    t.bigint "anime_id"
    t.bigint "anime_series_id"
    t.datetime "created_at", null: false
    t.text "error_message"
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["anime_id"], name: "index_crawl_requests_on_anime_id"
    t.index ["anime_series_id"], name: "index_crawl_requests_on_anime_series_id"
    t.index ["status"], name: "index_crawl_requests_on_status"
    t.check_constraint "(anime_id IS NULL) <> (anime_series_id IS NULL)", name: "crawl_requests_exactly_one_target"
  end

  create_table "data_check_findings", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "data_check_result_id", null: false
    t.text "detail"
    t.string "label", null: false
    t.bigint "record_id"
    t.string "record_type"
    t.datetime "updated_at", null: false
    t.index ["data_check_result_id"], name: "index_data_check_findings_on_data_check_result_id"
    t.index ["record_type", "record_id"], name: "index_data_check_findings_on_record_type_and_record_id"
  end

  create_table "data_check_results", force: :cascade do |t|
    t.string "check_key", null: false
    t.datetime "created_at", null: false
    t.bigint "data_check_run_id", null: false
    t.text "error_message"
    t.integer "findings_count", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["data_check_run_id", "check_key"], name: "index_data_check_results_on_data_check_run_id_and_check_key", unique: true
    t.index ["data_check_run_id"], name: "index_data_check_results_on_data_check_run_id"
  end

  create_table "data_check_runs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "error_message"
    t.datetime "finished_at"
    t.datetime "started_at", null: false
    t.string "status", null: false
    t.string "trigger", null: false
    t.datetime "updated_at", null: false
    t.datetime "attribution_notified_at"
    t.index ["started_at"], name: "index_data_check_runs_on_started_at"
  end

  create_table "platform_link_attempts", force: :cascade do |t|
    t.integer "attempts_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "last_attempted_at", null: false
    t.datetime "next_attempt_at", null: false
    t.integer "platform", null: false
    t.bigint "song_id", null: false
    t.datetime "updated_at", null: false
    t.index ["platform", "next_attempt_at"], name: "index_platform_link_attempts_on_platform_and_next_attempt_at"
    t.index ["song_id", "platform"], name: "index_platform_link_attempts_on_song_id_and_platform", unique: true
  end

  create_table "platform_links", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "platform", null: false
    t.string "platform_track_id", null: false
    t.bigint "song_id", null: false
    t.datetime "updated_at", null: false
    t.index ["song_id", "platform"], name: "index_platform_links_on_song_id_and_platform", unique: true
    t.index ["song_id"], name: "index_platform_links_on_song_id"
  end

  create_table "review_tasks", force: :cascade do |t|
    t.string "kind", null: false
    t.string "target_type", null: false
    t.bigint "target_id", null: false
    t.string "trigger", null: false
    t.string "status", default: "pending", null: false
    t.string "result"
    t.jsonb "proposal"
    t.string "confidence"
    t.text "reason"
    t.text "evidence"
    t.jsonb "sources"
    t.jsonb "applied_changes"
    t.text "error_message"
    t.datetime "decided_at"
    t.bigint "resolved_by_user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["kind", "target_type", "target_id"], name: "index_review_tasks_on_active_target", unique: true, where: "((status)::text = ANY ((ARRAY['pending'::character varying, 'processing'::character varying])::text[]))"
    t.index ["resolved_by_user_id"], name: "index_review_tasks_on_resolved_by_user_id"
    t.index ["status", "kind"], name: "index_review_tasks_on_status_and_kind"
    t.index ["target_type", "target_id"], name: "index_review_tasks_on_target_type_and_target_id"
  end

  create_table "series_songs", force: :cascade do |t|
    t.bigint "anime_series_id", null: false
    t.datetime "created_at", null: false
    t.bigint "song_id", null: false
    t.integer "song_type", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["anime_series_id", "song_id"], name: "index_series_songs_on_anime_series_id_and_song_id", unique: true
    t.index ["anime_series_id"], name: "index_series_songs_on_anime_series_id"
    t.index ["song_id"], name: "index_series_songs_on_song_id"
  end

  create_table "settings", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "key", null: false
    t.datetime "updated_at", null: false
    t.string "value"
    t.index ["key"], name: "index_settings_on_key", unique: true
  end

  create_table "songs", force: :cascade do |t|
    t.bigint "album_id"
    t.bigint "artist_id", null: false
    t.datetime "created_at", null: false
    t.bigint "created_by_user_id"
    t.text "notes"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.bigint "updated_by_user_id"
    t.index ["album_id"], name: "index_songs_on_album_id"
    t.index ["artist_id"], name: "index_songs_on_artist_id"
    t.index ["created_by_user_id"], name: "index_songs_on_created_by_user_id"
    t.index ["updated_by_user_id"], name: "index_songs_on_updated_by_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.datetime "confirmation_sent_at"
    t.string "confirmation_token"
    t.datetime "confirmed_at"
    t.datetime "created_at", null: false
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.integer "role", default: 0, null: false
    t.string "unconfirmed_email"
    t.datetime "updated_at", null: false
    t.index ["confirmation_token"], name: "index_users_on_confirmation_token", unique: true
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  add_foreign_key "anime_songs", "animes"
  add_foreign_key "anime_songs", "songs"
  add_foreign_key "animes", "anime_series"
  add_foreign_key "artist_relations", "artists", column: "from_artist_id"
  add_foreign_key "artist_relations", "artists", column: "to_artist_id"
  add_foreign_key "artists", "animes"
  add_foreign_key "artists", "users", column: "created_by_user_id"
  add_foreign_key "artists", "users", column: "updated_by_user_id"
  add_foreign_key "attribution_decisions", "attribution_requests"
  add_foreign_key "attribution_decisions", "songs"
  add_foreign_key "attribution_decisions", "users", column: "created_by_user_id"
  add_foreign_key "attribution_requests", "anime_series"
  add_foreign_key "attribution_requests", "data_check_runs"
  add_foreign_key "crawl_requests", "anime_series"
  add_foreign_key "crawl_requests", "animes"
  add_foreign_key "data_check_findings", "data_check_results"
  add_foreign_key "data_check_results", "data_check_runs"
  add_foreign_key "platform_link_attempts", "songs"
  add_foreign_key "platform_links", "songs"
  add_foreign_key "review_tasks", "users", column: "resolved_by_user_id"
  add_foreign_key "series_songs", "anime_series"
  add_foreign_key "series_songs", "songs"
  add_foreign_key "songs", "albums"
  add_foreign_key "songs", "artists"
  add_foreign_key "songs", "users", column: "created_by_user_id"
  add_foreign_key "songs", "users", column: "updated_by_user_id"
end
