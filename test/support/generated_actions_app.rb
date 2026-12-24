# frozen_string_literal: true

require 'test_helper'

# Copied into the app the App template's S3 test generates (GEN-081), never run in this gem's suite: the
# actions ping_root, ping_member and ping_collection, requested by real users.
module Abilities
  # Who isn't an admin may list and open users, but has none of the actions (thecore_auth_commons merges
  # every Abilities class).
  class GeneratedActionsTest
    include CanCan::Ability

    def initialize(user)
      can [:index, :show], User if user
    end
  end
end

class GeneratedActionsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  PASSWORD = 'Str0ng-Passw0rd!'

  setup do
    @admin = create_user('generated-admin@example.com', admin: true)
    @user = create_user('generated-user@example.com', admin: false)
    @model = "#{rails_admin.dashboard_path}user"
    @pages = { rails_admin.dashboard_path => '/ping_root', @model => '/user/ping_collection',
               "#{@model}/#{@user.id}" => "/user/#{@user.id}/ping_member" }
  end

  test 'an admin sees and opens the three actions' do
    sign_in @admin
    @pages.each do |page, link|
      get page
      assert_response :success, page
      assert_select "a[href$='#{link}']", { minimum: 1 }, "#{page} has no link to #{link}"
      get css_select("a[href$='#{link}']").first['href']
      assert_response :success, link
    end
  end

  test 'a user not authorised for them sees the same pages without the actions, and can not open them' do
    sign_in @user
    @pages.each do |page, link|
      get page
      assert_response :success, page
      assert_select "a[href*='ping_']", 0
      get "#{rails_admin.dashboard_path.chomp('/')}#{link}"
      assert_response :redirect, link
    end
  end

  private

  def create_user(email, admin:)
    User.create!(email: email, password: PASSWORD, password_confirmation: PASSWORD, admin: admin)
  end
end
