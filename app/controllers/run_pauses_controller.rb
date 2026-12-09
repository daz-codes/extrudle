# "Pause job" on a running log (Daz, 4 Dec 2026): the log ends with what's made
# and the rest of the order goes back in the queue (ProductionRun::Pause).
class RunPausesController < ApplicationController
  include FloorOrOfficeLayout
  before_action :set_run

  def new
    @pause = ProductionRun::Pause.new(run: @run)
  end

  def create
    @pause = ProductionRun::Pause.new(run: @run, **params.expect(pause: %i[ at reason ]).to_h.symbolize_keys)
    @pause.user = Current.user
    if @pause.save
      rest = @pause.remainder
      redirect_to helpers.production_home_path, notice: "Despatch #{@run.despatch_number} is paused with #{helpers.kg(@run.total_g)} made." +
        (rest ? " The other #{helpers.kg(rest.planned_g)} is back on line #{rest.line.name} from #{helpers.plan_time(rest.starts_at)}." : "")
    else
      render :new, status: :unprocessable_content
    end
  end

  private
    def set_run
      @run = ProductionRun.find(params[:production_run_id])
    end
end
