class PasswordsMailer < ApplicationMailer
  # Action Mailer logs the entire message body at debug level.
  around_deliver { |_, delivery| ActionMailer::Base.logger.silence(Logger::INFO, &delivery) }

  def reset(user)
    @user = user
    mail subject: "Reset your password", to: user.email_address
  end
end
