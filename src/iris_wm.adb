--  Iris WM: the compositor's main procedure.
--
--  Start brings up the display, backend, renderer, allocator and scene. The
--  main procedure publishes the Wayland socket, blocks in the event loop until
--  SIGINT or SIGTERM, and tears the object graph down in the order documented
--  in Iris.Server.
--
--  The protocol globals beyond wl_shm (wl_compositor, xdg-shell and the rest)
--  move here in B3. Until then this main starts, accepts a connection and
--  exits cleanly; it does not yet draw a picture.

with Ada.Command_Line;
with Ada.Text_IO;

with Interfaces.C.Strings;

with Iris.Server;
with Iris.Wlroots.C_Types;
with Iris.Wlroots.Display;

procedure Iris_Wm is

   use Iris.Wlroots.C_Types;
   use type Iris.Server.Startup_Result;
   use type Interfaces.C.Strings.chars_ptr;

   Server         : Iris.Server.Instance;
   Result         : Iris.Server.Startup_Result;
   Display        : Opaque_Pointer;
   Socket         : Interfaces.C.Strings.chars_ptr;
   Socket_Missing : Boolean;

   procedure Fail (Message : String) is
   begin
      Ada.Text_IO.Put_Line (Ada.Text_IO.Standard_Error,
                            "iris_wm: " & Message);
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end Fail;

begin
   Result := Iris.Server.Start (Server);
   if Result /= Iris.Server.Succeeded then
      Fail ("server start failed");
      return;
   end if;

   Display := Iris.Server.Display_Handle (Server);
   Socket := Iris.Wlroots.Display.Add_Socket_Auto (Display);
   Socket_Missing := Socket = Interfaces.C.Strings.Null_Ptr;
   if Socket_Missing then
      Fail ("could not add a wayland socket");
      Iris.Server.Finish (Server);
      return;
   end if;

   Ada.Text_IO.Put_Line
     ("WAYLAND_DISPLAY=" & Interfaces.C.Strings.Value (Socket));
   Ada.Text_IO.Flush;

   Iris.Server.Run (Server);
   Iris.Server.Finish (Server);
end Iris_Wm;
