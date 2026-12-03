# Daily meter readings (Slice 15): the kWh each meter used on a production day,
# typed in on the floor or in the office. Each reading saves as it's typed
# (autosave_controller.js); a blank reading removes it.
class MeterReadingsController < ApplicationController
  include FloorOrOfficeLayout

  def show
    @day = day_param || ProductionDay.last_complete
    @meters = Meter.active.ordered
    @readings = MeterReading.where(day: @day, meter: @meters).index_by(&:meter_id)
  end

  def update
    day = day_param || raise(ActionController::BadRequest, "no day")
    meter = Meter.find(params.require(:meter_id))
    reading = MeterReading.find_or_initialize_by(meter:, day:)

    if params[:kwh].to_s.strip.empty?
      reading.destroy if reading.persisted?
      return respond(true, "Cleared")
    end

    reading.assign_attributes(kwh: params[:kwh], user: Current.user)
    saved = reading.save
    respond(saved, ("Saved: #{reading.kwh} kWh" if saved), reading)
  end

  private
    def day_param
      Date.iso8601(params[:day].to_s) if params[:day].present?
    rescue Date::Error
      nil
    end

    def respond(ok, message, reading = nil)
      error = reading && "Not saved: #{reading.errors.full_messages.to_sentence.downcase_first}"
      respond_to do |format|
        format.json { ok ? render(json: { message: }) : render(json: { error: }, status: :unprocessable_content) }
        format.html { redirect_to meter_readings_path(day: params[:day]), (ok ? :notice : :alert) => (ok ? message : error) }
      end
    end
end
