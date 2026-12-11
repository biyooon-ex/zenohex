defmodule Zenohex.Querier do
  @moduledoc """
  Interface for reusable Zenoh queriers via the native layer.

  Querier IDs are obtained from `Zenohex.Session.declare_querier/3`.
  A querier can issue multiple `get/3` requests while reusing its declaration-time
  configuration.
  """

  @type id :: reference()

  @type get_opts :: [
          attachment: binary() | nil,
          encoding: String.t(),
          parameters: String.t(),
          payload: binary() | nil
        ]

  @doc """
  Executes a query using the specified querier.

  The positional `timeout` controls how long this function waits while collecting
  replies. Declaration-time `:query_timeout` configured on the querier sets the
  Zenoh query timeout.

  Returns `{:ok, replies}` when the query is finalized (the reply channel is
  closed). `replies` may be an empty list: it means that no reply arrived before
  the query was finalized. It does not guarantee that no matching data exists or
  that no network failure occurred.

  Returns `{:error, :timeout}` if `timeout` expires before the query is finalized
  and no reply has been received. If some replies have been received when
  `timeout` expires, they are returned as `{:ok, replies}`.
  """
  @spec get(id(), non_neg_integer(), get_opts()) ::
          {:ok, [Zenohex.Sample.t() | Zenohex.Query.ReplyError.t()]}
          | {:error, :timeout}
          | {:error, reason :: term()}
  defdelegate get(id, timeout, opts \\ []), to: Zenohex.Nif, as: :querier_get

  @doc """
  Executes a query asynchronously using the specified querier.

  Each reply is sent as a message (`%Zenohex.Sample{}` or `%Zenohex.Query.ReplyError{}`)
  to `pid`. Unlike `get/3`, there is no way to know when all replies have been received;
  use an application-level protocol to determine when to stop waiting.
  """
  @spec get_async(id(), pid(), get_opts()) :: :ok | {:error, reason :: term()}
  def get_async(id, pid \\ self(), opts \\ []) do
    Zenohex.Nif.querier_get_async(id, pid, opts, Zenohex.ChannelConfig.get())
  end

  @doc """
  Undeclares the querier identified by the given ID.
  """
  @spec undeclare(id()) :: :ok | {:error, reason :: term()}
  defdelegate undeclare(id), to: Zenohex.Nif, as: :querier_undeclare
end
