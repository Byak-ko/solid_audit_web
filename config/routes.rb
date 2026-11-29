Rails.application.routes.draw do
  devise_for :users

  root "pages#home"

  get "dashboard", to: "dashboard#show", as: :dashboard

  resources :analyses, only: [ :index, :show, :create ] do
    get :report, on: :member
  end

  resources :saved_repositories, only: [ :create, :destroy ]

  resources :experiments, only: [ :index, :new, :create, :show, :destroy ] do
    post :import_thesis, on: :collection
    member do
      post :reanalyze
      post :repeat
      get :download
    end
  end

  get "up" => "rails/health#show", as: :rails_health_check
end
