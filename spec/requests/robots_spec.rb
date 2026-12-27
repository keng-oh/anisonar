require "rails_helper"

RSpec.describe "robots.txt", type: :request do
  # robots.txt を [ User-agent の一覧, 規則の行の一覧 ] のグループに分ける
  def groups
    response.body.split("\n\n").filter_map do |block|
      agents, rules = block.lines.map(&:chomp).partition { |line| line.start_with?("User-agent: ") }
      [ agents.map { |line| line.delete_prefix("User-agent: ") }, rules ] if agents.any?
    end
  end

  def rules_for(agent) = groups.find { |agents, _| agents.include?(agent) }&.last

  it "本番では管理画面などを禁止し、sitemap の場所を示す" do
    allow(Rails.env).to receive(:production?).and_return(true)

    get "/robots.txt"

    expect(response.media_type).to eq("text/plain")
    %w[/admin /sidekiq /api /users /mypage /shelf_songs].each do |path|
      expect(response.body).to include("Disallow: #{path}\n")
    end
    expect(response.body).to include("Sitemap: http://www.example.com/sitemap.xml")
    expect(rules_for("*")).to all(match(%r{\ADisallow: /\w}))
  end

  it "本番では AI の学習用クローラーにトップページだけを許可する" do
    allow(Rails.env).to receive(:production?).and_return(true)

    get "/robots.txt"

    training_bots = %w[GPTBot ClaudeBot Google-Extended Applebot-Extended Amazonbot meta-externalagent CCBot]
    training_bots.each { |bot| expect(rules_for(bot)).to eq([ "Allow: /$", "Disallow: /" ]), bot }
    # AI 検索用などは名指しせず、User-agent: * の規則に従わせる
    expect(groups.flat_map(&:first)).to match_array([ "*", *training_bots ])
  end

  it "本番以外ではすべての巡回を禁止する" do
    get "/robots.txt"

    expect(response.body).to include("Disallow: /\n")
    expect(response.body).not_to include("Sitemap:")
  end
end
