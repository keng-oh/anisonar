xml.instruct!
xml.urlset xmlns: "http://www.sitemaps.org/schemas/sitemap/0.9" do
  @urls.each do |url, lastmod|
    xml.url do
      xml.loc url
      xml.lastmod lastmod.iso8601
    end
  end
end
