# frozen_string_literal: true

require 'test_helper'
require 'open3'

# MDA-134: CORS covers Active Storage under the host's routes_prefix (#38). thecore_backend_commons sets
# it to RAILS_RELATIVE_URL_ROOT ("" in the Dummy app, "/" on SPOT installations), so the frontends'
# fetch() of a blob goes to /blobs/redirect/... and then /disk/..., not /rails/active_storage/....
class CorsActiveStorageTest < ActionDispatch::IntegrationTest
  ORIGIN = 'https://fe.example.com'

  def assert_cors(label)
    assert_equal ORIGIN, response.headers['Access-Control-Allow-Origin'], "#{label}: no CORS"
    assert_includes response.headers['Access-Control-Expose-Headers'].to_s, 'token', label
  end

  test 'MDA-134 the CORS paths follow the Active Storage routes prefix' do
    assert_equal %w[/api/* /cable /rails/active_storage/* /blobs/* /disk/* /representations/*],
                 ModelDrivenApi.cors_paths(root: '/', active_storage_prefix: '/')
    assert_equal %w[/api/* /cable /rails/active_storage/* /blobs/* /disk/* /representations/*],
                 ModelDrivenApi.cors_paths(root: '', active_storage_prefix: '')
    assert_equal %w[/api/* /cable /rails/active_storage/*],
                 ModelDrivenApi.cors_paths(root: '', active_storage_prefix: nil)
    assert_equal %w[/api/* /cable /rails/active_storage/*],
                 ModelDrivenApi.cors_paths(root: '', active_storage_prefix: '/rails/active_storage')
    assert_equal %w[/app/api/* /app/cable /app/rails/active_storage/*
                    /files/blobs/* /files/disk/* /files/representations/*],
                 ModelDrivenApi.cors_paths(root: '/app/', active_storage_prefix: '/files/')
  end

  test 'MDA-134 a blob fetch gets CORS on the redirect and on the disk file (routes prefix "")' do
    assert_equal '', Rails.application.config.active_storage.routes_prefix
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new('%PDF-1.4 x'), filename: 'report.pdf',
                                                  content_type: 'application/pdf')
    path = Rails.application.routes.url_helpers.rails_blob_path(blob, only_path: true)
    assert path.start_with?('/blobs/redirect/'), path

    process :options, path, headers: { 'Origin' => ORIGIN, 'Access-Control-Request-Method' => 'GET' }
    assert_equal ORIGIN, response.headers['Access-Control-Allow-Origin']

    get path, headers: { 'Origin' => ORIGIN }
    assert_response :found
    assert_cors('redirect')
    disk = URI(response.location).path
    assert disk.start_with?('/disk/'), disk

    get disk, headers: { 'Origin' => ORIGIN }
    assert_response :ok
    assert_cors('disk')
    assert_equal '%PDF-1.4 x', response.body
  ensure
    blob&.purge
  end

  test 'MDA-134 a host that keeps the default routes prefix gets CORS on /rails/active_storage blobs' do
    script = <<~RUBY
      ENV["RAILS_ENV"] = "test"
      ENV.delete("REDIS_URL")
      ENV["SECRET_KEY_BASE"] ||= "a" * 64
      require_relative "test/dummy/config/environment"
      blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "a.txt")
      path = Rails.application.routes.url_helpers.rails_blob_path(blob, only_path: true)
      req = ->(p) { Rack::MockRequest.new(Rails.application).get(p, "HTTP_ORIGIN" => "#{ORIGIN}", "HTTP_HOST" => "www.example.com") }
      redirect = req.(path)
      disk = req.(URI(redirect.headers["location"]).path)
      blob.purge
      puts [path, redirect.status, redirect.headers["access-control-allow-origin"], disk.status, disk.headers["access-control-allow-origin"]].join("|")
    RUBY
    out, err, status = Open3.capture3({ 'DUMMY_ACTIVE_STORAGE_ROUTES_PREFIX' => '/rails/active_storage' },
                                      'ruby', '-e', script, chdir: File.expand_path('../..', __dir__))
    assert status.success?, err
    path, redirect_status, redirect_cors, disk_status, disk_cors = out.lines.last.strip.split('|')
    assert path.start_with?('/rails/active_storage/blobs/redirect/'), path
    assert_equal ['302', ORIGIN, '200', ORIGIN], [redirect_status, redirect_cors, disk_status, disk_cors]
  end
end
