Rails.application.routes.draw do
  devise_for :users

  root "pages#home"

  get "dashboard", to: "dashboard#show", as: :dashboard

  resources :analyses, only: [ :index, :show, :create ]

  resources :saved_repositories, only: [ :create, :destroy ]

  get "up" => "rails/health#show", as: :rails_health_check
end
