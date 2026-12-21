class PasswordsController < ApplicationController
  layout "auth"
  allow_unauthenticated_access
  allow_unapproved_computers
  before_action :set_user_by_token, only: %i[ edit update ]
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_password_path, alert: "Try again later." }

  def new
  end

  def create
    if user = User.active.find_by(email_address: params[:email_address])
      PasswordsMailer.reset(user).deliver_later
    end

    redirect_to new_session_path, notice: "Password reset instructions sent (if user with that email address exists)."
  end

  def reset
  end

  def edit
  end

  def update
    if @user.update(params.permit(:password, :password_confirmation))
      @user.sessions.destroy_all
      redirect_to new_session_path, notice: "Password has been reset."
    else
      alert = @user.errors.of_kind?(:password_confirmation, :confirmation) ? "Passwords did not match." : @user.errors.full_messages.to_sentence
      flash.now[:alert] = alert
      render :edit, status: :unprocessable_content
    end
  end

  private
    def set_user_by_token
      no_store
      @token = request.request_parameters["token"].to_s
      @user = User.active.find_by_password_reset_token!(@token)
    rescue ActiveSupport::MessageVerifier::InvalidSignature, ActiveRecord::RecordNotFound
      redirect_to new_password_path, alert: "Password reset link is invalid or has expired."
    end
end
