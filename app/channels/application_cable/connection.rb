module ApplicationCable
  class Connection < ActionCable::Connection::Base
    identified_by :current_user

    def connect
      session = Session.resume(cookies.signed[:session_id]) do |user|
        !Device.required? || user.sign_in_anywhere? || Device.find_by_token(cookies.signed[Device::COOKIE])
      end
      reject_unauthorized_connection unless session
      self.current_user = session.user
    end
  end
end
