require "rails_helper"

RSpec.describe AlbumImportJob do
  let(:anime) { create(:anime) }
  let(:admin) { create(:user, :admin) }
  let(:album) { Album.create!(spotify_album_id: "al1", name: "青空サウンドトラック") }
  let(:failure_class) { Struct.new(:title, :reason) }
  let(:result_class) { Struct.new(:album, :created_count, :existing_count, :failures) }
  let(:reports) { [] }

  before do
    allow(Rails.error).to receive(:report) { |error, **options| reports << [ error, options ] }
  end

  def failures(*titles) = titles.map { |title| failure_class.new(title, "保存できませんでした") }

  def stub_import(failed: [])
    allow(Albums::ImportService).to receive(:call).and_return(result_class.new(album, 2, 1, failed))
  end

  def perform(to_series: false, song_type: "soundtrack")
    described_class.perform_now("al1", anime.id, to_series, song_type, admin.id)
  end

  it "ai_collection キューで、再試行は 3 回" do
    expect(described_class.new.queue_name).to eq("ai_collection")
    expect(described_class.get_sidekiq_options["retry"]).to eq(3)
  end

  it "アルバム ID・作品・帰属先・種別・実行者を取り込みに渡す" do
    stub_import

    perform(to_series: false, song_type: "soundtrack")

    expect(Albums::ImportService).to have_received(:call)
      .with(hash_including(spotify_album_id: "al1", anime: anime, to_series: false, song_type: "soundtrack", user: admin)).once
  end

  it "帰属先がシリーズ共通なら to_series を true で渡す" do
    stub_import

    perform(to_series: true, song_type: "image")

    expect(Albums::ImportService).to have_received(:call).with(hash_including(to_series: true, song_type: "image")).once
  end

  it "失敗したトラックが無ければ報告しない" do
    stub_import

    perform

    expect(reports).to be_empty
  end

  it "失敗したトラックがあれば、まとめて 1 回だけ報告し、message にアルバム名と曲名を入れる" do
    stub_import(failed: failures("朝の歌", "夜の歌"))

    perform

    expect(reports.size).to eq(1)
    error, options = reports.first
    expect(error).to be_a(Exception)
    expect(options).to include(handled: false)
    expect(error.message).to include("青空サウンドトラック", "朝の歌", "夜の歌")
    expect(error.message).not_to include("ほか")
  end

  it "失敗が 5 件ちょうどなら、すべての曲名を入れて「ほか」は付けない" do
    titles = %w[壱の歌 弐の歌 参の歌 肆の歌 伍の歌]
    stub_import(failed: failures(*titles))

    perform

    message = reports.sole.first.message
    expect(message).to include(*titles)
    expect(message).not_to include("ほか")
  end

  it "失敗が 6 件以上なら、先頭の 5 件の曲名と「ほか N 曲」を入れる" do
    stub_import(failed: failures("壱の歌", "弐の歌", "参の歌", "肆の歌", "伍の歌", "陸の歌", "漆の歌"))

    perform

    message = reports.sole.first.message
    expect(message).to include("青空サウンドトラック", "壱の歌", "弐の歌", "参の歌", "肆の歌", "伍の歌")
    expect(message).not_to include("陸の歌")
    expect(message).not_to include("漆の歌")
    expect(message).to match(/ほか\s*2\s*曲/)
  end

  it "Spotify の API のエラーは rescue せず、再試行に任せる" do
    allow(Albums::ImportService).to receive(:call).and_raise(Spotify::Client::Error, "HTTP 503")

    expect { perform }.to raise_error(Spotify::Client::Error, "HTTP 503")
  end
end
