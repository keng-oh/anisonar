require "webmock/rspec"

# AniList GraphQL の代役。実装のクエリの形に寄りすぎないよう、リクエストの中身を見て応答を組み立てる。
# 題名の検索には results を順にそのまま返し（本物の検索も別の期を上位に返す）、作品 ID の指定には library から引く
module FakeAnilist
  ENDPOINT = %r{\Ahttps://graphql\.anilist\.co}
  PER_PAGE_MAX = 50 # 本物の Page が 1 回に返す上限

  def anilist_media(id:, title:, year:, english: nil)
    {
      "id" => id,
      "title" => { "native" => title, "romaji" => "Romaji #{id}", "english" => english },
      "synonyms" => [],
      "seasonYear" => year,
      "startDate" => { "year" => year, "month" => 4, "day" => 1 },
      "coverImage" => { "extraLarge" => anilist_cover_url(id), "large" => anilist_cover_url(id, "medium") }
    }
  end

  def anilist_cover_url(id, size = "large")
    "https://s4.anilist.co/file/anilistcdn/media/anime/cover/#{size}/bx#{id}-abcDEF123456.jpg"
  end

  def stub_anilist(results: [], library: results)
    stub_request(:post, ENDPOINT).to_return do |request|
      body = JSON.parse(request.body)
      query = body["query"]
      variables = body["variables"] || {}

      found =
        if query.match?(/\bid(_in)?\s*:/)
          ids = variables.except("page", "perPage").values.flatten.grep(Integer)
          library.select { |media| ids.include?(media["id"]) }
        else
          results
        end

      data =
        if query.match?(/\bPage\b/)
          per_page = [ variables["perPage"] || query[/perPage\s*:\s*(\d+)/, 1]&.to_i || PER_PAGE_MAX, PER_PAGE_MAX ].min
          page = variables["page"] || 1
          slice = found.each_slice(per_page).to_a[page - 1] || []
          { "Page" => { "pageInfo" => { "hasNextPage" => found.size > page * per_page, "currentPage" => page }, "media" => slice } }
        else
          { "Media" => found.first }
        end

      { status: 200, headers: { "Content-Type" => "application/json" }, body: { "data" => data }.to_json }
    end
  end
end

RSpec.configure do |config|
  config.include FakeAnilist
end
