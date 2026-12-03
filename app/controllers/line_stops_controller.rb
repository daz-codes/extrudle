# "Extruder stopped" and "Running again" on the Floor page (Daz, 4 Dec 2026).
# On restart the stop goes on the plan as unplanned maintenance (LineStop#restart!)
# and the jobs after it move later.
class LineStopsController < ApplicationController
  include FloorOrOfficeLayout
  before_action :set_stop, only: %i[ edit_restart restart ]

  def new
    line = Line.active.find(params.require(:line_id))
    @stop = LineStop.new(line:, stopped_at: Time.current.change(sec: 0))
  end

  def create
    @stop = LineStop.new(params.expect(line_stop: %i[ line_id stopped_at reason ]))
    @stop.stopped_by = Current.user
    if @stop.save
      redirect_to floor_root_path, notice: "Line #{@stop.line.name} is recorded as stopped since #{l(@stop.stopped_at, format: "%a %-d %b %H:%M")}. Press Running again when it restarts."
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit_restart
    return redirect_to(floor_root_path, alert: "Line #{@stop.line.name} is already running again.") unless @stop.open?

    @stop.restarted_at = Time.current.change(sec: 0)
  end

  def restart
    return redirect_to(floor_root_path, alert: "Line #{@stop.line.name} is already running again.") unless @stop.open?

    typed = params.dig(:line_stop, :restarted_at).presence
    @stop.restart!(at: typed ? Time.zone.parse(typed) : Time.current, user: Current.user)
    redirect_to floor_root_path, notice: "Line #{@stop.line.name} is running again. #{helpers.duration_text(@stop.planned_minutes)} of unplanned maintenance went on the plan and the jobs after it moved later."
  rescue ActiveRecord::RecordInvalid, Schedule::Error, ArgumentError => e
    flash.now[:alert] = e.is_a?(ActiveRecord::RecordInvalid) ? e.record.errors.full_messages.to_sentence : e.message
    @stop.restarted_at ||= Time.current.change(sec: 0)
    render :edit_restart, status: :unprocessable_content
  end

  private
    def set_stop
      @stop = LineStop.find(params[:id])
    end
end
