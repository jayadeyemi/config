# SOC260005 Object Store (`soc260005-data:data`)

This guide explains how to upload and manage files in your Jetstream2 Object Store for:

- Container (bucket): `soc260005-data`
- Prefix (folder-like path): `data/`
- Effective object path pattern: `soc260005-data:data/<filename>`

Reference: https://docs.openstack.org/horizon/latest/user/manage-containers.html

## Open the Jetstream2 Horizon Dashboard and Select Project `SOC260005`

1. Log in to the Horizon dashboard at: https://js2.jetstream-cloud.org/.
2. Select the correct project from the top-left project selector.
3. Go to **Project -> Object Store -> Containers**.

## Upload a File to `soc260005-data:data/`

1. Open the container `soc260005-data`.
2. If needed, create the pseudo-folder `data` (or use object names starting with `data/`).
3. Click **Upload File**.
4. Set the object name to include the prefix, for example:
   - `data/myfile.csv`
   - `data/folder1/results.parquet`
5. Choose your local file and click **Upload File**.

## Manage Existing Objects

Inside container `soc260005-data`, you can:

- **Edit/replace an object**: menu -> **Edit** -> select new file -> **Update Object**
- **Delete an object**: menu -> **Delete Object**
- **Copy an object**: menu -> **Copy** -> set destination container/path/name -> **Copy Object**

## Notes

- Keep shared dataset files under the `data/` prefix so Jupyter users see them at `/mnt/data`.
- Pseudo-folders in Swift are virtual; they are represented by object name prefixes.
