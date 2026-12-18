FactoryBot.define do
  factory :review_task do
    kind { Reviews::ArtistClassification::KEY }
    association :target, factory: :artist
    trigger { :import }
  end
end
