class FileReport < ApplicationRecord
  belongs_to :analysis
  has_many :violations, dependent: :destroy
  has_many :security_findings, dependent: :destroy
end
