class SavedRepository < ApplicationRecord
  belongs_to :user

  validates :github_url, presence: true
  validates :name, presence: true
  validates :github_url, uniqueness: { scope: :user_id }
end
