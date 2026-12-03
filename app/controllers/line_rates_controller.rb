class LineRatesController < ApplicationController
  include MasterData
  before_action :set_product_spec

  def create
    line = Line.active.find_by(id: params.dig(:line_rate, :line_id))
    return redirect_to(@product_spec, alert: "Choose an active line.") unless line

    @line_rate = @product_spec.line_rates.find_or_initialize_by(line:)
    @line_rate.kg_per_hour = params.dig(:line_rate, :kg_per_hour)
    save_and_redirect
  end

  def update
    @line_rate = @product_spec.line_rates.find(params[:id])
    @line_rate.kg_per_hour = params.dig(:line_rate, :kg_per_hour)
    save_and_redirect
  end

  def destroy
    line_rate = @product_spec.line_rates.find(params[:id])
    line_rate.destroy!
    redirect_to @product_spec, notice: "Rate for line #{line_rate.line.name} was removed.", status: :see_other
  end

  private
    def set_product_spec
      @product_spec = ProductSpec.find(params[:product_spec_id])
    end

    # The spec page saves each rate as it's typed (autosave_controller.js, JSON).
    def save_and_redirect
      saved = @line_rate.save
      respond_to do |format|
        format.json do
          if saved
            render json: { message: "Saved: #{@line_rate.kg_per_hour} kg/h on #{@line_rate.line.name}" }
          else
            render json: { error: "Not saved: #{@line_rate.errors.full_messages.to_sentence.downcase_first}" }, status: :unprocessable_content
          end
        end
        format.html do
          if saved
            redirect_to @product_spec, notice: "Rate for line #{@line_rate.line.name} saved."
          else
            redirect_to @product_spec, alert: "Line #{@line_rate.line.name}: #{@line_rate.errors.full_messages.to_sentence}"
          end
        end
      end
    end
end
