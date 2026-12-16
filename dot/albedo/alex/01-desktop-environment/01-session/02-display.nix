_: {
  services = {
    kanshi = {
      settings = let
        profiles = [
          {
            profile = {
              name = "standard";
              outputs = [
                {
                  criteria = "$INTERNAL";
                  status = "enable";
                }
              ];
            };
          }
          {
            profile = {
              name = "school";
              outputs = [
                {
                  criteria = "$INTERNAL";
                }
                {
                  criteria = "$SCHOOL";
                  position = "0,-1440";
                }
              ];
            };
          }
          {
            profile = {
              name = "home";
              outputs = [
                {
                  criteria = "$INTERNAL";
                }
                {
                  criteria = "$HOME";
                  position = "-1920,0";
                }
              ];
            };
          }
        ];
        outputs = [
          {
            output = {
              criteria = "eDP-1";
              alias = "INTERNAL";
            };
          }
          {
            output = {
              criteria = "Dell Inc. DELL UP2716D *";
              alias = "SCHOOL";
            };
          }
          {
            output = {
              criteria = "Samsung Display Corp. UV3342C *";
              alias = "HOME";
            };
          }
        ];
      in
        profiles ++ outputs;
    };
  };
}
