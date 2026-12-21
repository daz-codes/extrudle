# Suppliers, matched by name: new names are added, existing ones updated.
class Import::Suppliers < Import::Base
  column :name, required: true, aliases: %w[ supplier supplier_name company raw_material_supplier_name ], example: "Albion Polymers"
  column :known_as, label: "Known as", aliases: %w[ trade_name trading_name aka ], example: "Albion", hint: "The name people use, if different."
  column :country, example: "United Kingdom"
  column :contact_name, label: "Contact", aliases: %w[ contact_name contact_person ], example: "Sam Price"
  column :email, aliases: %w[ email_address ], example: "sales@albion.example"
  column :second_email, aliases: %w[ email_2 second_email_address other_email ], example: "orders@albion.example"
  column :payment_terms, aliases: %w[ terms ], example: "30 days end of month"
  column :phone, aliases: %w[ telephone tel phone_number ], example: "01632 960000"
  column :currency, example: "GBP", hint: "GBP, EUR or USD."
  column :incoterm, aliases: %w[ incoterms default_incoterm ], example: "DAP", hint: "EXW, FCA, FOB, CIF, DAP, DDP…"
  column :sage_account_ref, label: "Sage account ref", aliases: %w[ pl_code sage_account sage_ref account_ref ], example: "S.X001", hint: "The purchase ledger (PL) code."
  column :notes

  def self.description = "Matched by name: new suppliers are added, existing ones updated."

  private
    def import_row(values)
      name = require_value(values, "name", "Name")
      supplier = Supplier.where("LOWER(name) = ?", name.downcase).first || Supplier.new
      attributes = values.slice("name", "known_as", "country", "contact_name", "email", "second_email", "payment_terms", "phone", "sage_account_ref", "notes")
      attributes["currency"] = values["currency"].upcase if values["currency"]
      attributes["incoterm"] = values["incoterm"].upcase if values["incoterm"]
      [ name, save_record(supplier, attributes) ]
    end
end
