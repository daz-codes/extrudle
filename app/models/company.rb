# Our own company details, from config/company.yml.
module Company
  module_function

  def details
    @details ||= Rails.application.config_for(:company)
  end

  def name = details.fetch(:name)
  def address = Array(details[:address])
  def delivery_address = Array(details[:delivery_address]).presence || address

  def contact_lines
    [ details[:phone], details[:email] ].compact_blank
  end

  def registration_lines
    [ ("VAT no. #{details[:vat_number]}" if details[:vat_number].present?),
      ("Company no. #{details[:company_number]}" if details[:company_number].present?) ].compact
  end

  def po_terms = details[:po_terms]

  # Written by, authorised by, issue number and date for a paper form, e.g. form("5.4.1.1").
  # People's names (written by, authorised by) are kept out of the public repo:
  # config/company.yml has placeholders, and the real ones come from the
  # encrypted credentials (company: { forms: { "5.4.1.1": { written_by: … } } }).
  def form(number)
    from_file = (details[:forms] || {}).transform_keys(&:to_s).fetch(number.to_s, {})
    secret = Rails.application.credentials.dig(:company, :forms, number.to_s.to_sym) ||
             Rails.application.credentials.dig(:company, :forms, number.to_s) || {}
    from_file.merge(secret.to_h.symbolize_keys)
  end
end
