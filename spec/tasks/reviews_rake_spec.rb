require 'rails_helper'
require 'rake'

RSpec.describe "reviews rake tasks" do
  before(:all) { Rails.application.load_tasks if Rake::Task.tasks.empty? }

  def run(name, kind)
    Rake::Task[name].reenable
    Rake::Task[name].invoke(kind)
  end

  before { create_list(:artist, 2) }

  it "preview は件数を表示し、積まない" do
    expect { run("reviews:preview", "artist_classification") }.to output(/2 件/).to_stdout
    expect(ReviewTask.count).to eq(0)
  end

  it "enqueue は積む" do
    expect { run("reviews:enqueue", "artist_classification") }.to output(/2 件積みました/).to_stdout
    expect(ReviewTask.where(trigger: "bulk").count).to eq(2)
  end

  it "未知の種類はエラー" do
    expect { run("reviews:enqueue", "unknown") }.to raise_error(ArgumentError)
  end
end
