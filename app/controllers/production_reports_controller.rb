# Reports › Production (Slice 15): the production manager's monthly production outputs sheet,
# kept by the app. A year shows each line's monthly totals, the combined total
# and the average per running day; a month shows each day with the meter readings.
class ProductionReportsController < ApplicationController
  require_role :admin, :office

  def index
    @years = ProductionReport::Year.available
    year = params[:year].to_i
    @report = ProductionReport::Year.new(@years.include?(year) ? year : @years.first)
  end

  def show
    date = Date.strptime(params[:month].to_s, "%Y-%m")
    @month = ProductionReport::Month.new(date.year, date.month)
  rescue Date::Error
    redirect_to production_reports_path, alert: "That isn't a month."
  end
end
