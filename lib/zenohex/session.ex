defmodule Zenohex.Session do
  @moduledoc """
  Interface for managing Zenoh sessions and related operations.

  This module provides functions to open and close Zenoh sessions, publish
  and retrieve data, and declare publishers, subscribers, and queryables.

  Internally, all operations are forwarded to the native layer via NIFs.

  Typical usage starts with `open/0` or `open/1` to create a session,
  followed by operations such as `put/4`, `get/4`, or `declare_publisher/3`.

  ## Examples

      iex> {:ok, session_id} = Zenohex.Session.open()
      iex> Zenohex.Session.put(session_id, "key/expr", "payload")
      iex> Zenohex.Session.close(session_id)

  This module serves as the main entry point for using Zenoh in Elixir.
  """

  @typedoc """
  An identifier for a session.
  """
  @type id :: reference()

  @typedoc """
  The global unique id of a Zenoh session.

  see. https://docs.rs/zenoh/latest/zenoh/session/struct.ZenohId.html
  """
  @type zid :: String.t()

  @typedoc """
  A Timestamp is formatted to a String as such: "<RFC3339> /<hlc_id_hexadecimal>"

  `2025-07-16T01:34:56.871273403Z/208a2ec783ec4527a39cc1d5559c70e9`

  see. https://docs.rs/zenoh/latest/zenoh/time/struct.Timestamp.html
  """
  @type zenoh_timestamp_string :: String.t()

  @type congestion_control :: :drop | :block | :block_first

  @type priority ::
          :real_time
          | :interactive_high
          | :interactive_low
          | :data_high
          | :data
          | :data_low
          | :background

  @type query_target :: :best_matching | :all | :all_complete
  @type query_consolidation :: :auto | :none | :monotonic | :latest
  @type reply_key_expr :: :matching_query | :any
  @type locality :: :session_local | :remote | :any

  @type put_opts :: [
          attachment: binary() | nil,
          allowed_destination: locality(),
          congestion_control: congestion_control(),
          encoding: String.t(),
          express: boolean(),
          priority: priority(),
          timestamp: zenoh_timestamp_string()
        ]

  @type delete_opts :: [
          attachment: binary() | nil,
          allowed_destination: locality(),
          congestion_control: congestion_control(),
          express: boolean(),
          priority: priority(),
          timestamp: zenoh_timestamp_string()
        ]

  @type get_opts :: [
          accept_replies: reply_key_expr(),
          attachment: binary() | nil,
          allowed_destination: locality(),
          congestion_control: congestion_control(),
          consolidation: query_consolidation(),
          encoding: String.t(),
          express: boolean(),
          payload: binary() | nil,
          priority: priority(),
          target: query_target(),
          query_timeout: non_neg_integer()
        ]

  @type querier_opts :: [
          accept_replies: reply_key_expr(),
          allowed_destination: locality(),
          congestion_control: congestion_control(),
          consolidation: query_consolidation(),
          express: boolean(),
          priority: priority(),
          query_timeout: non_neg_integer(),
          target: query_target()
        ]

  @type publisher_opts :: [
          allowed_destination: locality(),
          congestion_control: congestion_control(),
          encoding: String.t(),
          express: boolean(),
          priority: priority()
        ]

  @type subscriber_opts :: [
          allowed_origin: locality()
        ]

  @type queryable_opts :: [
          allowed_origin: locality(),
          complete: boolean()
        ]

  defmodule Info do
    @moduledoc """
    A struct that corresponds one-to-one to `zenoh::session::SessionInfo`.

    see. https://docs.rs/zenoh/latest/zenoh/session/struct.SessionInfo.html
    """

    @type t :: %__MODULE__{
            zid: Zenohex.Session.zid(),
            routers_zid: [Zenohex.Session.zid()] | [],
            peers_zid: [Zenohex.Session.zid()] | []
          }

    defstruct [
      :zid,
      :routers_zid,
      :peers_zid
    ]
  end

  @doc """
  Opens a session using Zenoh default config.

  Internally opens a session via `open/1`, using `Zenohex.Config.default/0`.
  """
  @spec open() :: {:ok, session_id :: id()} | {:error, reason :: term()}
  def open(), do: open(Zenohex.Config.default())

  @doc """
  Opens a session with the given configuration.

  You can pass either:

  - a JSON5 string (JSON is supported as a subset of JSON5), or
  - an Elixir map.

  When a map is provided, it is first normalized and validated via
  `Zenohex.ConfigMap.merge/2`, then encoded to JSON and passed to the NIF.

  Each call returns a distinct `session_id`, including when multiple sessions
  use the same configured Zenoh ID.

  ## Parameters

  - `config` : A JSON5 string or Elixir map representing the Zenoh configuration.

  > ### Important {: .info}
  >
  > The returned `session_id` must be held for as long as the session is in use.
  > If it is not held and gets garbage-collected by the BEAM,
  > the underlying session in Rust will be automatically dropped and closed.

  ## Examples

      iex> {:ok, session_id} =
      ...> File.read!("test/support/fixtures/DEFAULT_CONFIG.json5") |>
      ...> Zenohex.Session.open()

      iex> {:ok, session_id} = Zenohex.ConfigMap.default() |> Zenohex.Session.open()
  """
  @spec open(String.t() | map()) :: {:ok, session_id :: id()} | {:error, reason :: term()}
  def open(config) when is_binary(config), do: Zenohex.Nif.session_open(config)

  def open(config) when is_map(config) do
    with {:ok, normalized} <- Zenohex.ConfigMap.merge(%{}, config),
         {:ok, json} <- encode_json(normalized) do
      Zenohex.Nif.session_open(json)
    end
  end

  defp encode_json(value) do
    try do
      {:ok, JSON.encode!(value)}
    rescue
      error -> {:error, {:json_encode_failed, error}}
    end
  end

  @doc """
  Closes a session.

  Releases all resources associated with the given `session_id`.
  After calling this function, the `session_id` must not be used for session
  operations other than `closed?/1`.

  ## Parameters

  - `session_id` : The session identifier returned by `open/1`.
  """
  @spec close(session_id :: id()) :: :ok | {:error, reason :: term()}
  defdelegate close(session_id), to: Zenohex.Nif, as: :session_close

  @doc """
  Checks whether a session is closed from Zenohex's perspective.

  Returns `true` when the underlying Zenoh session is closed or when the
  session is no longer present in Zenohex's session registry. The latter also
  applies after `close/1` has removed the session from the registry.

  This function is the only session operation supported with a `session_id`
  after `close/1`.

  ## Examples

      iex> {:ok, session_id} = Zenohex.Session.open()
      iex> Zenohex.Session.closed?(session_id)
      false
      iex> :ok = Zenohex.Session.close(session_id)
      iex> Zenohex.Session.closed?(session_id)
      true
  """
  @spec closed?(session_id :: id()) :: boolean()
  defdelegate closed?(session_id), to: Zenohex.Nif, as: :session_is_closed

  @doc """
  Publishes a payload to the given `key_expr` within an open session.

  This function sends a value (as a binary) to the specified key expression.

  ## Parameters

  - `session_id` : The session identifier returned by `open/0` or `open/1`.
  - `key_expr` : The key expression to publish to.
  - `payload` : The value to publish, as a binary.
  - `opts` : Options for the publish operation.

  ## Examples

      iex> {:ok, session_id} = Zenohex.Session.open()
      iex> Zenohex.Session.put(session_id, "key/expr", "payload")
      :ok
  """
  @spec put(session_id :: id(), String.t(), binary(), put_opts()) ::
          :ok | {:error, reason :: term()}
  defdelegate put(session_id, key_expr, payload, opts \\ []),
    to: Zenohex.Nif,
    as: :session_put

  @doc """
  Deletes data matching the given `key_expr`.

  ## Parameters

  - `session_id` : The session identifier returned by `open/0` or `open/1`.
  - `key_expr` : The key expression to delete.
  - `opts` : Options for the delete operation.

  ## Examples

      iex> {:ok, session_id} = Zenohex.Session.open()
      iex> Zenohex.Session.delete(session_id, "key/expr")
      :ok
  """
  @spec delete(session_id :: id(), String.t(), delete_opts()) ::
          :ok | {:error, reason :: term()}
  defdelegate delete(session_id, key_expr, opts \\ []),
    to: Zenohex.Nif,
    as: :session_delete

  @doc """
  Query data with the given `selector`.

  ## Parameters

  - `session_id` : The session identifier returned by `open/0` or `open/1`.
  - `selector` : The selector to query.
  - `timeout` : Timeout in milliseconds to wait for query replies.
  - `opts` : Options for the get operation.

  ## Return values

  Returns `{:ok, replies}` when the query is finalized (the reply channel is
  closed). `replies` may be an empty list: it means that no reply arrived before
  the query was finalized. It does not guarantee that no matching data exists or
  that no network failure occurred.

  Returns `{:error, :timeout}` if `timeout` expires before the query is finalized
  and no reply has been received. If some replies have been received when
  `timeout` expires, they are returned as `{:ok, replies}`.

  ## Examples

      iex> {:ok, session_id} = Zenohex.Session.open()
      iex> Zenohex.Session.get(session_id, "key/expr", 100)
      {:ok, [%Zenohex.Sample{}]}
  """
  @spec get(session_id :: id(), String.t(), non_neg_integer(), get_opts()) ::
          {:ok, [Zenohex.Sample.t() | Zenohex.Query.ReplyError.t()]}
          | {:error, :timeout}
          | {:error, reason :: term()}
  defdelegate get(session_id, selector, timeout, opts \\ []),
    to: Zenohex.Nif,
    as: :session_get

  @doc """
  New zenoh timestamp string associated with the given session.

  ## Parameters

  - `session_id` : The session identifier returned by `open/0` or `open/1`.

  ## Examples

      iex> {:ok, session_id} = Zenohex.Session.open()
      iex> {:ok, zenoh_timestamp} = Zenohex.Session.new_timestamp(session_id)
      iex> [timestamp, zenoh_id_string] = String.split(zenoh_timestamp, "/")
      iex> {:ok, %DateTime{}, 0} = DateTime.from_iso8601(timestamp)
  """
  @spec new_timestamp(session_id :: id()) ::
          {:ok, zenoh_timestamp_string()} | {:error, reason :: term()}
  defdelegate new_timestamp(session_id),
    to: Zenohex.Nif,
    as: :session_new_timestamp

  @doc """
  Get information about the zenoh Session.

  ## Parameters

  - `session_id` : The session identifier returned by `open/0` or `open/1`.

  ## Examples

      iex> {:ok, session_id} = Zenohex.Session.open()
      iex> {:ok, %Zenohex.Session.Info{}} = Zenohex.Session.info(session_id)
  """
  @spec info(session_id :: id()) :: {:ok, Zenohex.Session.Info.t()} | {:error, reason :: term()}
  defdelegate info(session_id),
    to: Zenohex.Nif,
    as: :session_info

  @doc """
  Declares a publisher associated with the given session and `key_expr`.

  ## Parameters

    - `session_id`: Identifier of the session returned by `open/0` or `open/1`.
    - `key_expr`: Key expression to publish under.
    - `opts`: Options for configuring the publisher.

  > ### Important {: .info}
  >
  > The returned `publisher_id` must be held for as long as the publisher is in use.
  > If it is not held and gets garbage-collected by the BEAM,
  > the underlying publisher in Rust will be automatically dropped.
  """
  @spec declare_publisher(session_id :: id(), String.t(), publisher_opts()) ::
          {:ok, publisher_id :: Zenohex.Publisher.id()} | {:error, reason :: term()}
  defdelegate declare_publisher(session_id, key_expr, opts \\ []),
    to: Zenohex.Nif,
    as: :session_declare_publisher

  @doc """
  Declares a reusable querier associated with the given session and `key_expr`.

  Unlike `get/4`, which performs a one-shot query, a querier keeps the
  declaration alive and can execute multiple `Zenohex.Querier.get/3` calls
  with different per-request options.

  ## Parameters

    - `session_id`: Identifier of the session returned by `open/0` or `open/1`.
    - `key_expr`: Key expression to query under.
    - `opts`: Options for configuring the reusable querier.

  > ### Important {: .info}
  >
  > The returned `querier_id` must be held for as long as the querier is in use.
  > If it is not held and gets garbage-collected by the BEAM,
  > the underlying querier in Rust will be automatically dropped.
  """
  @spec declare_querier(session_id :: id(), String.t(), querier_opts()) ::
          {:ok, querier_id :: Zenohex.Querier.id()} | {:error, reason :: term()}
  defdelegate declare_querier(session_id, key_expr, opts \\ []),
    to: Zenohex.Nif,
    as: :session_declare_querier

  @doc """
  Declares a subscriber for the specified `key_expr`.

  ## Parameters

    - `session_id`: Identifier of the session returned by `open/0` or `open/1`.
    - `key_expr`: Key expression to subscribe to.
    - `pid`: Process to receive subscription messages. Defaults to the calling process.
      - Messages are delivered as `Zenohex.Sample`.
    - `opts`: Options for configuring the subscriber.

  > ### Important {: .info}
  >
  > The returned `subscriber_id` must be held for as long as the subscriber is in use.
  > If it is not held and gets garbage-collected by the BEAM,
  > the underlying subscriber in Rust will be automatically dropped.
  """
  @spec declare_subscriber(session_id :: id(), String.t(), pid(), subscriber_opts()) ::
          {:ok, subscriber_id :: Zenohex.Subscriber.id()} | {:error, reason :: term()}
  def declare_subscriber(session_id, key_expr, pid \\ self(), opts \\ []) do
    Zenohex.Nif.session_declare_subscriber(
      session_id,
      key_expr,
      pid,
      opts,
      Zenohex.ChannelConfig.get()
    )
  end

  @doc """
  Declares a queryable for the specified `key_expr`.

  ## Parameters

    - `session_id`: Identifier of the session returned by `open/0` or `open/1`.
    - `key_expr`: Key expression that the queryable will handle.
    - `pid`: Process to receive query messages. Defaults to the calling process.
       - Messages are delivered as `Zenohex.Query`
    - `opts`: Options for configuring the queryable.

  > ### Important {: .info}
  >
  > The returned `queryable_id` must be held for as long as the queryable is in use.
  > If it is not held and gets garbage-collected by the BEAM,
  > the underlying queryable in Rust will be automatically dropped.
  """
  @spec declare_queryable(session_id :: id(), String.t(), pid(), queryable_opts()) ::
          {:ok, queryable_id :: Zenohex.Queryable.id()} | {:error, reason :: term()}
  def declare_queryable(session_id, key_expr, pid \\ self(), opts \\ []) do
    Zenohex.Nif.session_declare_queryable(
      session_id,
      key_expr,
      pid,
      opts,
      Zenohex.ChannelConfig.get()
    )
  end
end
