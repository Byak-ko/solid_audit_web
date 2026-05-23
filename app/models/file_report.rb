class FileReport < ApplicationRecord
  belongs_to :analysis
  has_many :violations, dependent: :destroy
end
