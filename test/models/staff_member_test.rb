require "test_helper"

class StaffMemberTest < ActiveSupport::TestCase
  test "initials are capitals, unique and at most 4 letters" do
    member = StaffMember.create!(name: "  Jo   Bloggs ", initials: "j.b.")
    assert_equal [ "Jo Bloggs", "JB" ], [ member.name, member.initials ]

    assert_not StaffMember.new(name: "Dan Hart", initials: "dh").valid?, "Dave Hirst has DH"
    assert_not StaffMember.new(name: "Long", initials: "ABCDE").valid?
    assert_not StaffMember.new(name: "", initials: "X").valid?
  end

  test "dropdown options list active staff and keep a value already on the form" do
    assert_equal [ [ "DH · Dave Hirst", "DH" ], [ "SO · Sam Okafor", "SO" ] ], StaffMember.initials_options
    assert_equal [ [ "Dave Hirst", "Dave Hirst" ], [ "Sam Okafor", "Sam Okafor" ] ], StaffMember.name_options("Dave Hirst")
    assert_includes StaffMember.initials_options("PM"), [ "PM", "PM" ], "an inactive person's initials on an old reel still show"
  end
end
