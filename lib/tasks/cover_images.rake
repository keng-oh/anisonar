namespace :cover_images do
  desc "Validate existing cover_image_url and re-resolve cleared ones via AniList"
  task revalidate: :environment do
    puts "Validating cover_image_url reachability..."
    cleared_ids = CoverImages::LinkValidator.call
    puts "Cleared #{cleared_ids.size} invalid cover_image_url(s)."

    count = CoverImages::BulkEnqueuer.call(animes: Anime.where(id: cleared_ids))
    puts "Enqueued #{count} CoverImageResolveJob(s)."
  end

  remove_mismatched = lambda do |dry_run:|
    result = Anilist::CoverImageVerifier.call(dry_run: dry_run)

    result.mismatched.each do |anime, media|
      puts "  不一致 ##{anime.id} #{anime.title} (#{anime.season}) <- #{media.dig('title', 'native')} (#{media['seasonYear']})"
    end
    result.errors.each { |message| puts "  照合に失敗: #{message}" }
    puts "#{dry_run ? '外す対象' : '外した画像'} #{result.mismatched.size}件 / 照合できない #{result.unverified_count}件"
  end

  # 本番の手動実行（Dokploy の Schedules）は環境変数を渡せないため、確認用は別のタスクにしている
  desc "付いている AniList の画像を照合し、題名か放送年の合わないものを外す"
  task remove_mismatched: :environment do
    remove_mismatched.call(dry_run: false)
  end

  desc "cover_images:remove_mismatched の結果を、保存せずに一覧で確認する"
  task preview_mismatched: :environment do
    remove_mismatched.call(dry_run: true)
  end
end
