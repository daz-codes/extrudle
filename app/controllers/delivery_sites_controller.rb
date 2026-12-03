# A customer's delivery sites, added and edited from the customer's page.
class DeliverySitesController < ApplicationController
  include MasterData
  before_action :set_customer
  before_action :set_site, only: %i[ edit update ]

  def create
    @delivery_site = @customer.delivery_sites.build(site_params)

    if @delivery_site.save
      redirect_to customer_path(@customer, anchor: "delivery_sites"), notice: "#{@delivery_site.name} was added."
    else
      @product_specs = @customer.product_specs.includes(line_rates: :line).by_code
      render "customers/show", status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @delivery_site.update(site_params)
      redirect_to customer_path(@customer, anchor: "delivery_sites"), notice: "#{@delivery_site.name} was updated."
    else
      render :edit, status: :unprocessable_content
    end
  end

  private
    def set_customer
      @customer = Customer.find(params[:customer_id])
    end

    def set_site
      @delivery_site = @customer.delivery_sites.find(params[:id])
    end

    def site_params
      params.expect(delivery_site: %i[ name address active ])
    end
end
