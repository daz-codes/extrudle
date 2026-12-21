require "test_helper"

class ApplicationCable::ConnectionTest < ActionCable::Connection::TestCase
  setup { @required = Rails.configuration.x.require_approved_computers }
  teardown { Rails.configuration.x.require_approved_computers = @required }

  test "requires an approved computer when the device policy is enabled" do
    Rails.configuration.x.require_approved_computers = true
    cookies.signed[:session_id] = users(:office).sessions.create!.id
    assert_reject_connection { connect }
  end

  test "accepts an approved computer and rejects it on reconnect after revocation" do
    Rails.configuration.x.require_approved_computers = true
    device = Device.approve!(name: "Office", approved_by: users(:admin))
    cookies.signed[:session_id] = users(:office).sessions.create!.id
    cookies.signed[Device::COOKIE] = device.token
    connect
    assert_equal users(:office), connection.current_user

    device.revoke!(by: users(:admin))
    assert_reject_connection { connect }
  end

  test "an admin allowed to sign in anywhere can connect without a device" do
    Rails.configuration.x.require_approved_computers = true
    users(:admin).update!(sign_in_anywhere: true)
    cookies.signed[:session_id] = users(:admin).sessions.create!.id
    connect
    assert_equal users(:admin), connection.current_user
  end

  test "connects with an active user's session" do
    session = users(:office).sessions.create!
    cookies.signed[:session_id] = session.id
    connect
    assert_equal users(:office), connection.current_user
  end

  test "rejects a deactivated user's session" do
    cookies.signed[:session_id] = users(:deactivated).sessions.create!.id
    assert_reject_connection { connect }
  end

  test "rejects idle sessions" do
    cookies.signed[:session_id] = users(:office).sessions.create!(updated_at: Session::IDLE_TIMEOUT.ago).id
    assert_reject_connection { connect }
  end

  test "rejects a missing session" do
    assert_reject_connection { connect }
  end
end
