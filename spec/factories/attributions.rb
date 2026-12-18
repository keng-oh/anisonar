FactoryBot.define do
  factory :attribution_request do
    anime_series
  end

  factory :attribution_decision do
    attribution_request
    song
    anime_series_id { attribution_request.anime_series_id }
    from_song_type { :op }
  end
end
