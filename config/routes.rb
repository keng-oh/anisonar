require "sidekiq/web"

Rails.application.routes.draw do
  # 一般の会員登録は閉じている（会員向けの機能を作るときに開き直す）。アカウント編集・削除のルートだけ残す
  devise_for :users, skip: :registrations
  devise_scope :user do
    resource :registration,
      only: [ :edit, :update, :destroy ],
      path: "users",
      controller: "devise/registrations",
      as: :user_registration
  end
  # ジョブの削除・再実行ができるので管理者だけに見せる。それ以外はルートが無い扱い（404）にして存在も知らせない
  authenticate :user, ->(user) { user.admin? } do
    mount Sidekiq::Web => "/sidekiq"
  end

  root to: "home#index"
  resources :animes, only: [ :index, :show ]
  resources :anime_series, only: [ :show ]
  resources :shelf_songs, only: [ :index ]
  get "terms" => "pages#terms", as: :terms
  get "privacy" => "pages#privacy", as: :privacy
  get "contact" => "pages#contact", as: :contact

  get "robots.txt", to: "robots#show", format: false
  get "sitemap.xml", to: "sitemaps#index", as: :sitemap_index, format: false, defaults: { format: :xml }
  get "sitemaps/:kind/:page.xml", to: "sitemaps#show", as: :sitemap, format: false, defaults: { format: :xml },
    constraints: { kind: /pages|animes|anime_series/, page: /[1-9]\d*/ }

  get "mypage" => "mypage#show", as: :mypage

  namespace :admin do
    root to: "dashboard#index"
    resources :animes, only: [ :index, :edit, :update ] do
      collection do
        post :bulk_cover_image_resolve
        post :bulk_enqueue_crawl_requests
      end
      member do
        post :enqueue_crawl_request
        post :album_import
      end
    end
    resources :songs, only: [ :new, :create, :edit, :update, :destroy ] do
      collection do
        get :all
      end
      member do
        post :spotify_link
      end
    end
    resources :artists, only: [ :index, :new, :create, :edit, :update, :destroy ] do
      member do
        post :spotify_link
      end
      resource :members, only: [ :edit, :update ], controller: "artist_members"
      resources :relations, only: [ :create, :destroy ], controller: "artist_relations"
    end
    resources :data_checks, only: [ :index, :show, :create ]
    resources :review_tasks, only: [ :index, :show, :create ] do
      member do
        post :apply
        post :dismiss
      end
    end
    resources :attribution_decisions, only: [ :index ]
    resources :attribution_reviews, only: [ :index ] do
      member do
        post :keep
      end
    end
    resources :integrations, only: [] do
      collection do
        get :cover_images
        get :crawl_requests
        post :bulk_enqueue_crawl_requests
        get :annict_sync
        post "annict_sync", to: "integrations#create_annict_sync", as: :create_annict_sync
      end
    end
    resources :crawl_requests, only: [ :destroy ] do
      collection do
        post :bulk_retry
      end
      member do
        post :retry
      end
    end
  end

  namespace :api do
    namespace :admin do
      resources :artists,      only: [ :index ] do
        member do
          get :spotify_candidates
          get :spotify_artist
        end
      end
      resources :animes,       only: [ :index ]
      resources :anime_series, only: [ :index ]
      resources :songs, only: [] do
        member do
          get :spotify_candidates
          get :spotify_track
        end
      end
    end

    namespace :n8n do
      resources :crawl_requests, only: [ :index, :update ] do
        member do
          post :songs
        end
      end
      resources :review_tasks, only: [ :index, :update ] do
        member do
          post :result
        end
      end
      resources :attribution_requests, only: [ :index, :update ] do
        member do
          post :decisions
        end
      end
    end
  end

  get "up" => "rails/health#show", as: :rails_health_check
end
