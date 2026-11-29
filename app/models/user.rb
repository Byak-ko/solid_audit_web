class User < ApplicationRecord
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable

  has_many :analyses, dependent: :nullify
  has_many :saved_repositories, dependent: :destroy
  has_many :experiments, dependent: :destroy
end
