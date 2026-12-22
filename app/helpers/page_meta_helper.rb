# 一般向けページの description・OGP・canonical。ビューで page_meta を呼んだページだけに、レイアウトが出す
module PageMetaHelper
  SITE_NAME = "Anisonar".freeze

  # title は <title> と og:title、canonical 省略時は現在のパス（クエリなし）の絶対 URL
  def page_meta(title:, description:, image: nil, canonical: nil)
    content_for :title, title
    @page_meta = { title:, description:, image:, canonical: canonical || (request.base_url + request.path) }
  end

  def page_meta_tags
    return if @page_meta.blank?

    meta = @page_meta
    image = meta[:image].to_s.match?(%r{\Ahttps?://}) ? meta[:image] : "#{request.base_url}/icon.png"

    safe_join([
      tag.meta(name: "description", content: meta[:description]),
      tag.link(rel: "canonical", href: meta[:canonical]),
      tag.meta(property: "og:title", content: meta[:title]),
      tag.meta(property: "og:description", content: meta[:description]),
      tag.meta(property: "og:type", content: "website"),
      tag.meta(property: "og:url", content: meta[:canonical]),
      tag.meta(property: "og:image", content: image),
      tag.meta(property: "og:site_name", content: SITE_NAME),
      tag.meta(property: "og:locale", content: "ja_JP"),
      tag.meta(name: "twitter:card", content: "summary")
    ], "\n    ")
  end
end
