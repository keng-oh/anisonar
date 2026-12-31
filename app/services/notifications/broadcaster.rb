module Notifications
  # 全部の通知先へ同じ内容を送る。通知先を足すときは CHANNELS に足す。
  # 設定していない通知先は、それぞれのチャネルが何もせずに返す
  module Broadcaster
    CHANNELS = [ Channels::Ntfy, Channels::Discord ].freeze

    # 省いた title・priority は、チャネルごとの既定（エラー通知の値）になる
    def self.notify(message, **options)
      CHANNELS.each { |channel| channel.new.notify(message, **options) }
    end
  end
end
