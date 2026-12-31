module AnimeSeriesHelper
  # 作品をまとめた放送年。「2013〜2023年」「2013年」。どの作品も時期が未設定なら nil
  def broadcast_years(animes)
    first, last = animes.filter_map(&:season_year).minmax
    return unless first

    first == last ? "#{first}年" : "#{first}〜#{last}年"
  end
end
