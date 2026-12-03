require "test_helper"

class Admin::StaffMembersControllerTest < ActionDispatch::IntegrationTest
  test "admins add and edit staff" do
    sign_in_as users(:admin)
    get admin_staff_members_path
    assert_response :success
    assert_select "td", "Dave Hirst"

    post admin_staff_members_path, params: { staff_member: { name: "Jo Bloggs", initials: "jb" } }
    assert_redirected_to admin_staff_members_path
    member = StaffMember.find_by!(initials: "JB")

    patch admin_staff_member_path(member), params: { staff_member: { active: "0" } }
    assert_not member.reload.active?

    post admin_staff_members_path, params: { staff_member: { name: "Dup", initials: "DH" } }
    assert_response :unprocessable_content
  end

  test "office and floor users can't manage staff" do
    sign_in_as users(:office)
    get admin_staff_members_path
    assert_response :redirect
  end
end
