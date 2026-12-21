require "application_system_test_case"

class SignInTest < ApplicationSystemTestCase
  test "a reset link accepts a corrected password without putting the token in the request path" do
    user = users(:office)
    token = user.password_reset_token
    visit reset_password_path(anchor: token)
    assert_selector "h1", text: "Choose a new password"
    assert_not_includes page.current_url, token
    fill_in "New password", with: "short"
    fill_in "Repeat new password", with: "short"
    click_on "Save password"
    assert_text "too short"
    fill_in "New password", with: "corrected-password"
    fill_in "Repeat new password", with: "corrected-password"
    click_on "Save password"
    assert_text "Password has been reset"
    assert user.reload.authenticate("corrected-password")
  end

  test "office user signs in and out" do
    sign_in users(:office)
    assert_text "Good to see you, Jo"

    click_on "Sign out"
    assert_selector "h1", text: "Sign in"
  end

  test "floor user lands on the floor screen" do
    sign_in users(:floor)
    assert_selector "h1", text: "Upcoming Jobs"
  end

  test "admin adds a floor user" do
    sign_in users(:admin)
    click_on "Users"
    click_on "Add user"

    fill_in "Name", with: "Nina Ashworth"
    fill_in "Email address", with: "nina@example.com"
    choose "user_role_floor"
    fill_in "Password", with: "night-shift-1"
    fill_in "Repeat password", with: "night-shift-1"
    click_on "Add user"

    assert_text "Nina Ashworth was added."
    assert_selector "td", text: "nina@example.com"
  end
end
