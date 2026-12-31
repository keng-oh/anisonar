module AnimeSeriesHelper
  # 作品をまとめた放送年。「2013〜2023年」「2013年」。どの作品も時期が未設定なら nil
  def broadcast_years(animes)
    first, last = animes.filter_map(&:season_year).minmax
    return unless first

    first == last ? "#{first}年" : "#{first}〜#{last}年"
  end

  # シリーズの中で作品を見分けられる短い名前。作品名の先頭からシリーズの名前を省く。
  # 単語の途中で切らないよう、後ろが空白・区切りの記号か、日本語に続く英数字（「〜オンラインII」）のときだけ省く
  def short_work_title(anime, series)
    rest = anime.title[/\A#{Regexp.escape(series.name)}(?:[[:space:]:：]+|(?=[〜～~(（「『【-])|(?<![a-z0-9])(?=[a-z0-9Ａ-Ｚ０-９Ⅰ-Ⅻ]))(.+)\z/i, 1]
    rest.presence || anime.title
  end
end
