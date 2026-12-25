# 問い合わせページのアドレス表示。機械的な収集を避けるため、HTML にはアドレスの文字列をそのまま出さない
module PagesHelper
  # data 属性に入れる値。ブラウザ側で atob して組み立てる
  def contact_email_data(email)
    Base64.strict_encode64(email)
  end

  # JavaScript が動かない環境向けの表記
  def contact_email_obfuscated(email)
    email.sub("@", " [at] ")
  end
end
