class ApplicationMailer < ActionMailer::Base
  # The SMTP account's own address (credentials smtp.from), else ours from
  # config/company.yml (Q116).
  default from: -> { ApplicationMailer.from_address }
  layout "mailer"

  def self.from_address
    address = Rails.application.credentials.dig(:smtp, :from).presence || Company.details[:email]
    email_address_with_name(address, Company.name)
  end

  # Whether email goes anywhere: production only sends once SMTP is set up.
  def self.sending? = ActionMailer::Base.perform_deliveries
end
