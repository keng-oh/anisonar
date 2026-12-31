# 最後に編集したのが人か。自動の処理で人の修正を上書きしないための判定
module HumanEditable
  extend ActiveSupport::Concern

  included do
    belongs_to :updated_by_user, class_name: "User", optional: true
  end

  def edited_by_human?
    updated_by_user.present? && !updated_by_user.ai?
  end
end
