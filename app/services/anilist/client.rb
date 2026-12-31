module Anilist
  # AniList GraphQL API クライアント。認証不要の公開API。
  # レート制限: 30 req/min 程度を想定し、呼び出し側でインターバルを設けること。
  class Client
    class Error < StandardError; end

    ENDPOINT = "https://graphql.anilist.co"
    # レート制限は 30 req/min（X-RateLimit-Limit で確認）
    REQUEST_INTERVAL = 2.seconds
    # Page の perPage の上限
    MAX_PER_PAGE = 50

    MEDIA_FIELDS = <<~GQL
      id
      title { romaji english native }
      synonyms
      seasonYear
      startDate { year }
      coverImage { extraLarge large }
    GQL

    # 単数の Media(search:) は別の期を 1 件だけ返すことがあるので、候補を複数受け取って呼び出し側で照合する
    SEARCH_QUERY = <<~GQL
      query ($search: String) {
        Page(perPage: 10) { media(search: $search, type: ANIME) { #{MEDIA_FIELDS} } }
      }
    GQL

    IDS_QUERY = <<~GQL
      query ($ids: [Int]) {
        Page(perPage: #{MAX_PER_PAGE}) { media(id_in: $ids, type: ANIME) { #{MEDIA_FIELDS} } }
      }
    GQL

    def initialize
      @conn = Faraday.new(url: ENDPOINT) do |f|
        f.request :json
        f.response :json
        f.request :retry, max: 2, interval: 2, backoff_factor: 2
        f.options.timeout = 15
      end
    end

    # @param title [String] 検索タイトル（日本語可）
    # @return [Array<Hash>] Media の候補（見つからない場合は空）
    def search_media(title)
      query_media(SEARCH_QUERY, search: title)
    end

    # @param ids [Array<Integer>] AniList の作品 ID（MAX_PER_PAGE 件まで）
    def media_by_ids(ids)
      query_media(IDS_QUERY, ids: ids)
    end

    private

    def query_media(query, variables)
      res = @conn.post do |req|
        req.headers["Content-Type"] = "application/json"
        req.body = { query: query, variables: variables }
      end

      raise Error, "HTTP #{res.status}: #{res.body.inspect}" unless res.success?
      raise Error, res.body["errors"].map { |e| e["message"] }.join(", ") if res.body["errors"].present?

      res.body.dig("data", "Page", "media") || raise(Error, "unexpected response: #{res.body.inspect}")
    rescue Faraday::Error => e
      raise Error, e.message
    end
  end
end
