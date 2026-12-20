namespace :reviews do
  # 本番では Dokploy の Schedules から流す。例: bin/rails "reviews:preview[artist_classification]"
  desc "見直しに回す対象の件数と先頭 20 件を表示する（積まない）"
  task :preview, [ :kind ] => :environment do |_, args|
    kind = Reviews::Registry.fetch(args[:kind].to_s)
    targets = Reviews::Enqueuer.unqueued(kind.bulk_targets, kind: kind::KEY)

    puts "#{kind::LABEL}: #{targets.count} 件"
    targets.order(:id).limit(20).each do |target|
      puts [ target.id, target.try(:name), target.try(:artist_type) ].compact.join("\t")
    end
  end

  desc "見直しに回す対象のタスクを積む"
  task :enqueue, [ :kind ] => :environment do |_, args|
    kind = Reviews::Registry.fetch(args[:kind].to_s)
    count = Reviews::Enqueuer.call(kind: kind::KEY, targets: kind.bulk_targets, trigger: :bulk)

    puts "#{kind::LABEL}: #{count} 件積みました"
  end
end
