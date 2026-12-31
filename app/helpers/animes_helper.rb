module AnimesHelper
  # 種別ごとに、開かなくても見える曲数
  VISIBLE_SONGS = 5

  # OP・ED は見出しだけ略さずに書く。ほかの種別は、曲の一覧などで使う表示名と同じ
  def song_type_heading(song_type)
    I18n.t("enums.song_type_heading.#{song_type}", default: song_type_label(song_type))
  end

  def song_row_badges(row)
    row.shared ? [ "シリーズ共通" ] : []
  end
end
