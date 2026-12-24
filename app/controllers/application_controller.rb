class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # アクセス解析の対象にするページだけ true にする（既定は計測しない）
  class_attribute :analytics_tracked, default: false
  helper_method :analytics_tracked
end
