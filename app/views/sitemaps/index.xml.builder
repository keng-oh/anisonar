xml.instruct!
xml.sitemapindex xmlns: "http://www.sitemaps.org/schemas/sitemap/0.9" do
  @sitemaps.each do |url, lastmod|
    xml.sitemap do
      xml.loc url
      xml.lastmod((lastmod || Date.current).iso8601)
    end
  end
end
