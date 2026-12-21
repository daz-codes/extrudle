module MasterDataHelper
  MASTER_DATA_SECTIONS = [
    [ "Specs", :product_specs ],
    [ "Customers", :customers ],
    [ "Suppliers", :suppliers ],
    # Stu's list has no sub categories, so the categories are the materials (21 Dec 2026).
    [ "Materials", :material_categories ],
    [ "Lines", :lines ],
    [ "Import", :imports ]
  ].freeze

  def master_data_page?
    controller_name == "master_data" || MASTER_DATA_SECTIONS.any? { |_, name| name.to_s == controller_name } || controller_name.in?(%w[ line_rates delivery_sites materials ])
  end

  def micron(value)
    value ? "#{number_with_delimiter(value)} µm" : "—"
  end

  def mm(value)
    value ? "#{number_with_delimiter(value)} mm" : "—"
  end

  # A tick for yes and nothing for no (screen readers hear "Yes" or "No").
  def yes_no(value)
    value ? check_mark : tag.span("No", class: "sr-only")
  end

  def status_badge(record)
    if record.active?
      tag.span("Active", class: "badge bg-ok-50 text-ok-700")
    else
      tag.span("Inactive", class: "badge badge-quiet")
    end
  end

  def antiblock_summary(spec)
    return "None" unless spec.antiblock?
    spec.antiblock_bp ? "#{spec.antiblock_pct}%" : check_mark
  end

  def antifog_summary(spec)
    spec.antifog_bp ? "#{spec.antifog_pct}%" : "None"
  end

  def silicone_summary(spec)
    return "None" if spec.silicone_none?
    [ spec.silicone.humanize, ("#{spec.silicone_pct}%" if spec.silicone_bp) ].compact.join(" ")
  end

  def reel_size_summary(spec)
    limit = spec.max_roll_on_side? ? "Max roll on side" : ("Max #{mm(spec.max_diameter_mm)} dia." if spec.max_diameter_mm)
    [ limit, (kg(spec.max_reel_g) if spec.max_reel_g) ].compact.join(" · ")
  end
end
