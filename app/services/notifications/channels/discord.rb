module Notifications
  module Channels
    class Discord
      def initialize(webhook_url: ENV["DISCORD_WEBHOOK_URL"])
        @webhook_url = webhook_url.presence
      end

      # priority は ntfy だけのもの。Discord には無いので使わない
      def notify(message, title: nil, priority: nil)
        return if @webhook_url.nil?

        Faraday.post(@webhook_url) do |req|
          req.headers["Content-Type"] = "application/json"
          req.body = { content: title ? "#{title}\n#{message}" : message }.to_json
        end
      rescue => e
        Rails.logger.error "[Notifications::Channels::Discord] notification failed: #{e.message}"
      end
    end
  end
end
