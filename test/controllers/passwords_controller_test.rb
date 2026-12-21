require "test_helper"

class PasswordsControllerTest < ActionDispatch::IntegrationTest
  setup { @user = users(:office) }

  test "new" do
    get new_password_path
    assert_response :success
  end

  test "create" do
    post passwords_path, params: { email_address: @user.email_address }
    assert_enqueued_email_with PasswordsMailer, :reset, args: [ @user ]
    assert_redirected_to new_session_path

    follow_redirect!
    assert_notice "reset instructions sent"
  end

  test "create for an unknown user redirects but sends no mail" do
    post passwords_path, params: { email_address: "missing-user@example.com" }
    assert_enqueued_emails 0
    assert_redirected_to new_session_path

    follow_redirect!
    assert_notice "reset instructions sent"
  end

  test "create for a deactivated user sends no mail" do
    post passwords_path, params: { email_address: users(:deactivated).email_address }
    assert_enqueued_emails 0
    assert_redirected_to new_session_path
  end

  test "a deactivated user's reset link is rejected" do
    post edit_password_path, params: { token: users(:deactivated).password_reset_token }
    assert_redirected_to new_password_path
  end

  test "the emailed token stays out of request URLs and logs even on a failed update" do
    output = StringIO.new
    logger = ActiveSupport::Logger.new(output)
    Rails.logger.broadcast_to(logger)
    begin
      email = PasswordsMailer.reset(@user).deliver_now
      link = URI(email.text_part.decoded.lines.second.strip)
      assert_equal reset_password_path, link.request_uri
      token = link.fragment
      assert_equal @user, User.find_by_password_reset_token!(token)
      get link.request_uri
      assert_response :success
      post edit_password_path, params: { token: }
      assert_response :success
      put password_path, params: { token:, password: "short" }
      assert_response :unprocessable_content
      assert_includes output.string, "Started POST"
      assert_includes output.string, "[FILTERED]"
      assert_not_includes output.string, token
      assert_not_includes output.string, "this password reset page"
    ensure
      Rails.logger.stop_broadcasting_to(logger)
    end
  end

  test "edit" do
    post edit_password_path, params: { token: @user.password_reset_token }
    assert_response :success
  end

  test "edit with invalid password reset token" do
    post edit_password_path, params: { token: "invalid token" }
    assert_redirected_to new_password_path

    follow_redirect!
    assert_notice "reset link is invalid"
  end

  test "update" do
    assert_changes -> { @user.reload.password_digest } do
      put password_path, params: { token: @user.password_reset_token, password: "brand-new-pass", password_confirmation: "brand-new-pass" }
      assert_redirected_to new_session_path
    end

    follow_redirect!
    assert_notice "Password has been reset"
  end

  test "update with a too-short password" do
    token = @user.password_reset_token
    assert_no_changes -> { @user.reload.password_digest } do
      put password_path, params: { token:, password: "short", password_confirmation: "short" }
      assert_response :unprocessable_content
      assert_select "input[name=token]", value: token
    end
  end

  test "update with non matching passwords" do
    token = @user.password_reset_token
    assert_no_changes -> { @user.reload.password_digest } do
      put password_path, params: { token:, password: "no", password_confirmation: "match" }
      assert_response :unprocessable_content
      assert_select "input[name=token]", value: token
    end

    assert_notice "Passwords did not match"
  end

  private
    def assert_notice(text)
      assert_select "div", /#{text}/
    end
end
