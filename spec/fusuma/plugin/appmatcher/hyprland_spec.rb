# frozen_string_literal: true

require "spec_helper"
require "stringio"
require "fusuma/plugin/appmatcher/hyprland"

module Fusuma
  module Plugin
    module Appmatcher
      RSpec.describe Hyprland do
        let(:hyprland) { Hyprland.new }

        describe "#initialize" do
          it "creates IO pipe for reader" do
            expect(hyprland.reader).to be_a(IO)
          end

          it "creates IO pipe for writer" do
            expect(hyprland.writer).to be_a(IO)
          end
        end

        describe Hyprland::Matcher do
          let(:matcher) { Hyprland::Matcher.new }

          before do
            allow(ENV).to receive(:[]).and_call_original
            allow(ENV).to receive(:fetch).and_call_original
          end

          describe "#active_application" do
            context "when hyprctl returns valid JSON" do
              before do
                allow(matcher).to receive(:`).with("hyprctl -j activewindow 2>/dev/null")
                  .and_return('{"class":"kitty","title":"terminal"}')
              end

              it "returns the window class" do
                expect(matcher.active_application).to eq("kitty")
              end
            end

            context "when hyprctl returns empty string" do
              before do
                allow(matcher).to receive(:`).with("hyprctl -j activewindow 2>/dev/null")
                  .and_return("")
              end

              it "returns nil" do
                expect(matcher.active_application).to be_nil
              end
            end

            context "when hyprctl returns empty object" do
              before do
                allow(matcher).to receive(:`).with("hyprctl -j activewindow 2>/dev/null")
                  .and_return("{}")
              end

              it "returns nil" do
                expect(matcher.active_application).to be_nil
              end
            end

            context "when hyprctl returns invalid JSON" do
              before do
                allow(matcher).to receive(:`).with("hyprctl -j activewindow 2>/dev/null")
                  .and_return("not json")
              end

              it "returns nil" do
                expect(matcher.active_application).to be_nil
              end
            end
          end

          describe "#on_active_application_changed" do
            before do
              allow(matcher).to receive(:active_application).and_return("firefox")
              sleep_calls = 0
              allow(matcher).to receive(:sleep).with(1) do
                sleep_calls += 1
                raise SystemExit if sleep_calls == 2
              end
            end

            it "resubscribes after the event socket reaches EOF" do
              first = StringIO.new("activewindow>>kitty,Terminal\n")
              second = StringIO.new("activewindow>>browser,Window\n")
              allow(matcher).to receive(:connect_to_socket2).and_return(first, second)

              names = []
              expect {
                matcher.on_active_application_changed { |name| names << name }
              }.to raise_error(SystemExit)
              expect(names).to eq(["kitty", "firefox", "browser"])
              expect(first).to be_closed
              expect(second).to be_closed
            end

            it "closes a reset socket and reconnects" do
              first = instance_double(UNIXSocket)
              allow(first).to receive(:gets).and_raise(Errno::ECONNRESET)
              expect(first).to receive(:close)
              second = StringIO.new("activewindow>>kitty,Terminal\n")
              allow(matcher).to receive(:connect_to_socket2).and_return(first, second)

              names = []
              expect {
                matcher.on_active_application_changed { |name| names << name }
              }.to raise_error(SystemExit)
              expect(names).to eq(["firefox", "kitty"])
              expect(second).to be_closed
            end

            it "clears stale focus if no application is active on reconnect" do
              allow(matcher).to receive(:active_application).and_return(nil)
              socket = StringIO.new("")
              allow(matcher).to receive(:connect_to_socket2).and_return(nil, socket)

              names = []
              expect {
                matcher.on_active_application_changed { |name| names << name }
              }.to raise_error(SystemExit)
              expect(names).to eq(["NOT FOUND"])
              expect(socket).to be_closed
            end

            it "closes the socket when the process exits while watching" do
              socket = StringIO.new("activewindow>>kitty,Terminal\n")
              allow(matcher).to receive(:connect_to_socket2).and_return(socket)
              expect(matcher).not_to receive(:sleep)

              expect {
                matcher.on_active_application_changed { raise SystemExit }
              }.to raise_error(SystemExit)
              expect(socket).to be_closed
            end

            it "retries when the socket is temporarily unavailable" do
              socket = StringIO.new("activewindow>>kitty,Terminal\n")
              allow(matcher).to receive(:connect_to_socket2).and_return(nil, socket)

              names = []
              expect {
                matcher.on_active_application_changed { |name| names << name }
              }.to raise_error(SystemExit)
              expect(names).to eq(["firefox", "kitty"])
              expect(socket).to be_closed
            end
          end

          describe "#running_applications" do
            context "when hyprctl returns valid clients" do
              before do
                allow(matcher).to receive(:`).with("hyprctl clients -j 2>/dev/null")
                  .and_return('[{"class":"kitty"},{"class":"firefox"},{"class":"kitty"}]')
              end

              it "returns unique window classes" do
                expect(matcher.running_applications).to contain_exactly("kitty", "firefox")
              end
            end

            context "when hyprctl returns empty array" do
              before do
                allow(matcher).to receive(:`).with("hyprctl clients -j 2>/dev/null")
                  .and_return("[]")
              end

              it "returns empty array" do
                expect(matcher.running_applications).to eq([])
              end
            end

            context "when hyprctl returns empty string" do
              before do
                allow(matcher).to receive(:`).with("hyprctl clients -j 2>/dev/null")
                  .and_return("")
              end

              it "returns empty array" do
                expect(matcher.running_applications).to eq([])
              end
            end
          end
        end
      end
    end
  end
end
