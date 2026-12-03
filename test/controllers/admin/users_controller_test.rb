require "test_helper"

class Admin::UsersControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:admin) }

  test "index lists users" do
    get admin_users_path
    assert_response :success
    assert_select "td", text: "Eric Kershaw"
  end

  test "office and floor users are kept out" do
    sign_out
    sign_in_as users(:office)
    get admin_users_path
    assert_redirected_to root_path

    sign_out
    sign_in_as users(:floor)
    get admin_users_path
    assert_redirected_to floor_root_path
  end

  test "creates a user" do
    assert_difference "User.count" do
      post admin_users_path, params: { user: { name: "New Op", email_address: "op@example.com", role: "floor",
                                               active: "1", password: "long-enough", password_confirmation: "long-enough" } }
    end
    assert_redirected_to admin_users_path
    assert User.find_by(email_address: "op@example.com").floor?
  end

  test "re-renders the form on invalid input" do
    assert_no_difference "User.count" do
      post admin_users_path, params: { user: { name: "", email_address: "x@example.com", role: "office", password: "long-enough", password_confirmation: "long-enough" } }
    end
    assert_response :unprocessable_content
  end

  test "updates without changing the password when left blank" do
    user = users(:office)
    digest = user.password_digest
    patch admin_user_path(user), params: { user: { name: "Jess O", role: "office", password: "", password_confirmation: "" } }
    assert_redirected_to admin_users_path
    assert_equal "Jess O", user.reload.name
    assert_equal digest, user.password_digest
  end

  test "deactivating a user ends their sessions" do
    user = users(:office)
    user.sessions.create!
    patch admin_user_path(user), params: { user: { active: "0" } }
    assert_not user.reload.active?
    assert_empty user.sessions
  end

  test "changing a user's password ends their sessions" do
    user = users(:floor)
    user.sessions.create!
    patch admin_user_path(user), params: { user: { password: "a-new-password", password_confirmation: "a-new-password" } }
    assert_redirected_to admin_users_path
    assert_empty user.reload.sessions
  end

  test "changing your own password keeps your current session" do
    admin = users(:admin)
    admin.sessions.create!
    patch admin_user_path(admin), params: { user: { password: "a-new-password", password_confirmation: "a-new-password" } }
    assert_equal [ Current.session ], admin.reload.sessions.to_a
  end

  test "admins cannot demote or deactivate themselves" do
    patch admin_user_path(users(:admin)), params: { user: { role: "office" } }
    assert_response :unprocessable_content
    assert users(:admin).reload.admin?

    patch admin_user_path(users(:admin)), params: { user: { active: "0" } }
    assert_response :unprocessable_content
    assert users(:admin).reload.active?
  end

  test "a user with no history can be deleted, with their sessions" do
    user = users(:deactivated)
    user.sessions.create!(user_agent: "test", ip_address: "127.0.0.1")
    get edit_admin_user_path(user)
    assert_select "button", "Delete user"

    assert_difference -> { User.count } => -1, -> { Session.count } => -1 do
      delete admin_user_path(user)
    end
    assert_redirected_to admin_users_path
    assert_equal "#{user.name} was deleted.", flash[:notice]
  end

  test "a user with history can't be deleted, only deactivated" do
    user = users(:office)
    PlanDraft.start!(user:)

    get edit_admin_user_path(user)
    assert_select "p", /Can't be deleted: they have 1 draft plan/
    assert_select "button", text: "Delete user", count: 0
    assert_select "button", "Deactivate"

    assert_no_difference -> { User.count } do
      delete admin_user_path(user)
    end
    assert_redirected_to edit_admin_user_path(user)
    assert_match "has 1 draft plan, so they can't be deleted. Deactivate them instead.", flash[:alert]

    patch admin_user_path(user), params: { user: { active: "0" } }
    assert_not user.reload.active?
  end

  test "admins can't delete themselves, and only admins can delete" do
    assert_no_difference -> { User.count } do
      delete admin_user_path(users(:admin))
    end
    assert_match "can't delete yourself", flash[:alert]

    sign_out
    sign_in_as users(:office)
    assert_no_difference -> { User.count } do
      delete admin_user_path(users(:deactivated))
    end
  end
end
