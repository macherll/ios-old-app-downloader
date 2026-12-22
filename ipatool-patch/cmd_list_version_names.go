package cmd

import (
	"errors"

	"github.com/avast/retry-go"
	"github.com/majd/ipatool/v2/pkg/appstore"
	"github.com/spf13/cobra"
)

// listVersionNamesCmd lists every available version of an app together with its
// human-readable version string (e.g. 7.4.9), using only App Store metadata.
func listVersionNamesCmd() *cobra.Command {
	var (
		appID         int64
		bundleID      string
		platformValue string
	)

	cmd := &cobra.Command{
		Use:   "list-version-names",
		Short: "List all available versions with human-readable version numbers",
		RunE: func(cmd *cobra.Command, args []string) error {
			if appID == 0 && bundleID == "" {
				return errors.New("either the app ID or the bundle identifier must be specified")
			}

			platform, err := appstore.ParsePlatform(platformValue)
			if err != nil {
				return err
			}

			infoResult, err := dependencies.AppStore.AccountInfo()
			if err != nil {
				return err
			}

			acc := infoResult.Account
			var lastErr error

			return retry.Do(func() error {
				if errors.Is(lastErr, appstore.ErrPasswordTokenExpired) {
					loginResult, err := dependencies.AppStore.Login(appstore.LoginInput{
						Email:    acc.Email,
						Password: acc.Password,
					})
					if err != nil {
						return err
					}
					acc = loginResult.Account
				}

				app := appstore.App{ID: appID}
				if bundleID != "" {
					lookupResult, err := dependencies.AppStore.Lookup(appstore.LookupInput{Account: acc, BundleID: bundleID, Platform: platform})
					if err != nil {
						return err
					}
					app = lookupResult.App
				}

				out, err := appstore.ListVersionNames(cmd.Context(), dependencies.AppStore, appstore.ListVersionsInput{
					Context:  cmd.Context(),
					Account:  acc,
					App:      app,
					Platform: platform,
				})
				if err != nil {
					return err
				}

				dependencies.Logger.Log().
					Interface("versions", out).
					Bool("success", true).
					Send()

				return nil
			},
				retry.LastErrorOnly(true),
				retry.DelayType(retry.FixedDelay),
				retry.Attempts(2),
				retry.RetryIf(func(err error) bool {
					lastErr = err
					return errors.Is(err, appstore.ErrPasswordTokenExpired)
				}),
			)
		},
	}

	cmd.Flags().Int64VarP(&appID, "app-id", "i", 0, "ID of the target app (required)")
	cmd.Flags().StringVarP(&bundleID, "bundle-identifier", "b", "", "The bundle identifier of the target app (overrides the app ID)")
	cmd.Flags().StringVar(&platformValue, "platform", "", "Platform to list versions for: iphone (iOS), ipad (iPadOS), appletv (tvOS), watchos, visionos, or macos")

	return cmd
}
