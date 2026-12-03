# Users › Staff: people who don't sign in, listed by name and initials so log
# forms can pick them from a dropdown.
class Admin::StaffMembersController < ApplicationController
  require_role :admin
  before_action :set_staff_member, only: %i[ edit update ]

  def index
    @staff_members = StaffMember.order(active: :desc, name: :asc)
  end

  def new
    @staff_member = StaffMember.new
  end

  def create
    @staff_member = StaffMember.new(staff_member_params)

    if @staff_member.save
      redirect_to admin_staff_members_path, notice: "#{@staff_member.name} was added."
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @staff_member.update(staff_member_params)
      redirect_to admin_staff_members_path, notice: "#{@staff_member.name} was updated."
    else
      render :edit, status: :unprocessable_content
    end
  end

  private
    def set_staff_member
      @staff_member = StaffMember.find(params[:id])
    end

    def staff_member_params
      params.expect(staff_member: %i[ name initials active ])
    end
end
