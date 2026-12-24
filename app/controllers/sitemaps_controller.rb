class SitemapsController < ApplicationController
  KINDS = %w[pages animes anime_series].freeze

  before_action { expires_in 1.hour, public: true }

  def index
    @content_updated_at = Sitemap::Entries.content_updated_at
    @sitemaps = KINDS.flat_map do |kind|
      (1..Sitemap::Entries.page_count(kind)).map { |page| [ sitemap_url(kind: kind, page: page), @content_updated_at ] }
    end
  end

  def show
    kind = params[:kind]
    page = params[:page].to_i
    return head :not_found unless KINDS.include?(kind) && page.between?(1, Sitemap::Entries.page_count(kind))

    @urls =
      case kind
      when "pages" then page_urls
      when "animes" then Sitemap::Entries.animes(page: page).map { |id, lastmod| [ anime_url(id), lastmod ] }
      else Sitemap::Entries.anime_series(page: page).map { |id, lastmod| [ anime_series_url(id), lastmod ] }
      end
  end

  private

  # トップは最新の年の棚（/）。canonical とそろえるため、最新の年の /?year= は載せない
  def page_urls
    lastmod = Sitemap::Entries.content_updated_at || Date.current
    [ root_url, animes_url, *Sitemap::Entries.shelf_years.map { |year| root_url(year: year) } ].map { |url| [ url, lastmod ] }
  end
end
