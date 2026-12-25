require "rails_helper"

RSpec.describe PagesHelper, type: :helper do
  it "contact_email_data は Base64 で戻せる値を返す" do
    expect(Base64.strict_decode64(helper.contact_email_data("a@example.com"))).to eq("a@example.com")
  end

  it "contact_email_obfuscated は @ を [at] に置き換える" do
    expect(helper.contact_email_obfuscated("a@example.com")).to eq("a [at] example.com")
  end
end
